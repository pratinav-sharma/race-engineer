import AVFoundation
import Combine

final class EngineerVoice: ObservableObject {
    // Match only complete calls. Never replace a changing figure or a longer instruction.
    static let clips = [
        "Radio check. Loud and clear.": "radio-check",
        "Safety car.": "safety-car",
        "Virtual safety car.": "virtual-safety-car",
        "Safety car coming in.": "safety-car-in",
        "Virtual safety car ending.": "virtual-safety-car-end",
        "Red flag.": "red-flag",
        "Planned stop this lap.": "stop-this-lap",
        "Planned stop next lap.": "stop-next-lap",
        "Use battery on the next straight.": "attack",
        "Keep battery for defense.": "defend",
        "Save battery this lap.": "recharge",
        "Protect the podium.": "protect",
        "Hold position for now.": "hold"
    ]

    @Published var selected = UserDefaults.standard.string(forKey: "engineerVoiceID") ?? "" {
        didSet { UserDefaults.standard.set(selected, forKey: "engineerVoiceID") }
    }
    @Published var usePack = UserDefaults.standard.bool(forKey: "engineerVoicePack") {
        didSet {
            UserDefaults.standard.set(usePack, forKey: "engineerVoicePack")
            refreshPack()
        }
    }
    @Published var useNatural = UserDefaults.standard.object(forKey: "naturalVoice") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(useNatural, forKey: "naturalVoice")
            if useNatural { natural.start() }
        }
    }
    let natural: NaturalVoice
    // Speech being prepared counts as speaking, or the microphone would hear the start of it.
    private var line: LinePlayer?
    // The voice whose sample is playing.
    @Published private(set) var sampling = ""
    // The spotter cuts in with its own player. The engineer pauses for it, then carries on.
    private let spotPlayer = SpotPlayer()
    private let spotSynth = AVSpeechSynthesizer()
    private let spotEnd = SpeechEnd()
    private var spot = 0
    private(set) var spotting = false
    private var pausedClip: AVAudioPlayer?
    private var deferred: String? // A line for the iPhone voice that came up meanwhile.
    private var generation = 0
    @Published private(set) var voices: [AVSpeechSynthesisVoice] = []
    @Published private(set) var packStatus = ""
    private let synth = AVSpeechSynthesizer()
    private var playing: AVAudioPlayer?
    private var players: [String:AVAudioPlayer] = [:]

    // `quickLines` are prepared first, because they are said with no time to spare.
    init(renderer: LineRenderer? = nil, quickLines: [String] = []) {
        natural = NaturalVoice(renderer: renderer, fixedLines: quickLines + Self.clips.keys.sorted())
        spotSynth.delegate = spotEnd
        refresh()
    }

    func start() { if useNatural { natural.start() } }

    // A race call, which nothing routine may interrupt. Samples give way to calls.
    var inCall: Bool { isSpeaking && sampling.isEmpty }
    var isSpeaking: Bool {
        line != nil || synth.isSpeaking || playing?.isPlaying == true || pausedClip != nil || deferred != nil
    }
    var current: AVSpeechSynthesisVoice? {
        voices.first { $0.identifier == selected } ?? voices.first ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    func refresh() {
        let available = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en-") && $0.gender == .male
        }
        voices = available.sorted {
            if $0.language != $1.language {
                if $0.language == "en-GB" { return true }
                if $1.language == "en-GB" { return false }
            }
            if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
            return $0.name < $1.name
        }
        if !selected.isEmpty && !voices.contains(where: { $0.identifier == selected }) {
            selected = ""
        }

        refreshPack()
    }

    private func refreshPack() {
        // Read the bounded set once so urgent radio calls need no filesystem access.
        players.removeAll()
        let folder = URL.documentsDirectory.appendingPathComponent("VoicePack", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                packStatus = "Use a local VoicePack folder."
                return
            }
        } catch {
            packStatus = "VoicePack unavailable. Using iPhone speech."
            return
        }
        guard usePack else { return }
        for (phrase,id) in Self.clips {
            let file = folder.appendingPathComponent(id + ".mp3")
            players[phrase] = Self.loadClip(file)
        }
        packStatus = "\(players.count) of \(Self.clips.count) clips ready"
    }

    static func loadClip(_ file: URL) -> AVAudioPlayer? {
        guard file.isFileURL, let info = try? file.resourceValues(forKeys: [.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...1_048_576).contains(size),
              let data = try? Data(contentsOf: file),
              let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.mp3.rawValue),
              player.duration > 0, player.duration <= 8 else { return nil }
        return player
    }

    func stop() {
        stopLine()
        playing?.stop()
        playing = nil
        pausedClip = nil
        deferred = nil
        synth.stopSpeaking(at: .immediate)
    }

    // A short recording in the app, so a voice can be heard before anything is downloaded.
    static func sample(_ id: String) -> URL? {
        NaturalSpeaker.all.first { $0.id == id }.flatMap {
            Bundle.main.url(forResource: "voice-" + $0.name, withExtension: "m4a")
        }
    }

    func playSample(_ id: String) {
        stop()
        guard let file = Self.sample(id), let clip = try? AVAudioPlayer(contentsOf: file), clip.play() else { return }
        playing = clip
        sampling = id
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + clip.duration) { [weak self] in
            if self?.generation == current { self?.sampling = "" }
        }
    }

    func speak(_ message: String) throws {
        guard useNatural && natural.isReady else { speakWithPhone(message); return }
        stopLine()
        let current = generation
        let finished: (Bool) -> Void = { [weak self] whole in
            guard let self, self.generation == current else { return }
            self.stopLine()
            // Repeat the whole call rather than leave half an instruction.
            if !whole { self.speakWithPhone(message) }
        }
        let player = LinePlayer(finished)
        if spotting { player.hold() }
        line = player
        natural.stream(message, audio: { player.add($0) }) { whole in
            if whole { player.finish() } else { finished(false) }
        }
    }

    private func stopLine() {
        generation += 1
        if !sampling.isEmpty { sampling = "" }
        natural.cancel()
        line?.stop()
        line = nil
    }

    // Get the sound output running while a car is near, so the call itself starts at once.
    func arm() { if useNatural { spotPlayer.start() } }
    var isArmed: Bool { !useNatural || spotPlayer.isRunning }
    func disarm() {
        if spotting { endSpot() }
        spotPlayer.stop()
        spotSynth.stopSpeaking(at: .immediate)
    }

    func cutIn(_ call: String) {
        if !sampling.isEmpty { stop() }
        spot += 1
        let current = spot
        if !spotting {
            spotting = true
            line?.hold()
            if let playing, playing.isPlaying { playing.pause(); pausedClip = playing }
            if synth.isSpeaking { synth.pauseSpeaking(at: .immediate) }
        }
        let finished: () -> Void = { [weak self] in
            guard let self, self.spot == current, self.spotting else { return }
            self.endSpot()
        }
        spotSynth.stopSpeaking(at: .immediate)
        if useNatural, let clip = natural.prepared(call), spotPlayer.play(Self.trimmed(clip), finished) { return }
        let utterance = AVSpeechUtterance(string: call)
        utterance.voice = self.current
        utterance.rate = 0.55
        spotEnd.watch(utterance, finished)
        spotSynth.speak(utterance)
        // The system may never report the end.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: finished)
    }

    private func endSpot() {
        spotting = false
        line?.release()
        pausedClip?.play()
        pausedClip = nil
        if synth.isPaused { synth.continueSpeaking() }
        if let message = deferred { deferred = nil; speakWithPhone(message) }
    }

    // The voice leaves silence around the words. Before, it delays the call. After, it holds up the engineer.
    static func trimmed(_ clip: [Float]) -> [Float] {
        guard let first = clip.firstIndex(where: { abs($0) > 0.01 }),
              let last = clip.lastIndex(where: { abs($0) > 0.01 }) else { return clip }
        let start = max(0, first - Int(0.01*NaturalVoice.sampleRate))
        return Array(clip[start..<min(clip.count, last + Int(0.1*NaturalVoice.sampleRate))])
    }

    private func speakWithPhone(_ message: String) {
        if spotting { deferred = message; return }
        if usePack, let clip = players[message] {
            clip.currentTime = 0
            if clip.play() {
                playing = clip
                return
            }
        }
        let utterance = AVSpeechUtterance(string: message)
        utterance.voice = current
        synth.speak(utterance)
    }
}

// Reports when one spoken line has been said in full.
private final class SpeechEnd: NSObject, AVSpeechSynthesizerDelegate {
    private var line: AVSpeechUtterance?
    private var done: (() -> Void)?

    func watch(_ utterance: AVSpeechUtterance, _ done: @escaping () -> Void) {
        line = utterance
        self.done = done
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { if self.line === utterance { self.done?() } }
    }
}
