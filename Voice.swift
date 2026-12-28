import AVFoundation
import SwiftUI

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
    private var generation = 0
    @Published private(set) var voices: [AVSpeechSynthesisVoice] = []
    @Published private(set) var packStatus = ""
    private let synth = AVSpeechSynthesizer()
    private var playing: AVAudioPlayer?
    private var players: [String:AVAudioPlayer] = [:]

    init(renderer: LineRenderer? = nil) {
        natural = NaturalVoice(renderer: renderer, fixedLines: Self.clips.keys.sorted())
        refresh()
    }

    func start() { if useNatural { natural.start() } }

    var isSpeaking: Bool { line != nil || synth.isSpeaking || playing?.isPlaying == true }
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
        synth.stopSpeaking(at: .immediate)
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
        line = player
        natural.stream(message, audio: { player.add($0) }) { whole in
            if whole { player.finish() } else { finished(false) }
        }
    }

    private func stopLine() {
        generation += 1
        natural.cancel()
        line?.stop()
        line = nil
    }

    private func speakWithPhone(_ message: String) {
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

struct VoiceSettings: View {
    @ObservedObject var voice: EngineerVoice
    @ObservedObject private var natural: NaturalVoice
    let preview: () -> Void
    @Environment(\.scenePhase) private var phase

    init(voice: EngineerVoice, preview: @escaping () -> Void) {
        self.voice = voice
        natural = voice.natural
        self.preview = preview
    }

    private func label(_ item: AVSpeechSynthesisVoice) -> String {
        let quality = item.quality == .premium ? "Premium" : item.quality == .enhanced ? "Enhanced" : "Standard"
        return "\(item.name) · \(item.language) · \(quality)"
    }

    // One picker for every voice. The empty tag is the iPhone's own.
    private var choice: Binding<String> {
        Binding(get: { voice.useNatural && natural.state != .unsupported ? natural.speaker : "" },
                set: { id in
                    if !id.isEmpty { natural.speaker = id }
                    voice.useNatural = !id.isEmpty
                })
    }

    private var status: String {
        switch natural.state {
        case .unsupported: return "Natural voices need iOS 18 or later."
        case .waiting: return "Downloads on Wi-Fi, \(NaturalVoice.downloadMB) MB. The iPhone voice speaks until then."
        case .downloading(let value): return "Downloading, \(Int(value*100)) percent. The iPhone voice speaks until then."
        case .loading: return "Getting the voice ready. The first time can take a minute."
        case .ready: return "Ready. Works without internet."
        case .failed: return "The voice could not be loaded. The iPhone voice is speaking."
        }
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                if natural.state != .unsupported {
                    Picker("Voice", selection: choice) {
                        ForEach(NaturalSpeaker.all) { Text($0.name).tag($0.id) }
                        Text("iPhone voice").tag("")
                    }.pickerStyle(.menu)
                }
                if natural.state == .unsupported || voice.useNatural {
                    Text(status).font(.subheadline)
                }
                if voice.useNatural && (natural.state == .waiting || natural.state == .failed) {
                    Button(natural.state == .failed ? "Try again" : "Download now") { natural.load() }
                        .buttonStyle(.bordered)
                }
                if natural.state == .unsupported || !voice.useNatural { phoneVoice }
                HStack {
                    Button("Radio check", action: preview)
                    if natural.state == .unsupported || !voice.useNatural {
                        Button("Refresh voices") { voice.refresh() }
                    }
                }.buttonStyle(.bordered)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
        } label: {
            Label("Engineer voice", systemImage: "waveform")
        }
        #if os(iOS)
        .onChange(of: phase) { value in
            if value == .active { voice.refresh() }
        }
        #endif
    }

    @ViewBuilder private var phoneVoice: some View {
        Picker("iPhone voice", selection: $voice.selected) {
            Text("Automatic").tag("")
            ForEach(voice.voices, id: \.identifier) { item in
                Text(label(item)).tag(item.identifier)
            }
        }.pickerStyle(.menu)
        Text(voice.current.map(label) ?? "System voice")
            .font(.caption).foregroundStyle(.secondary)
        Toggle("Use offline voice pack", isOn: $voice.usePack)
        if voice.usePack {
            Text(voice.packStatus).font(.subheadline)
            Text("Put matching MP3s in Files → On My iPhone → Apex → VoicePack. Your iPhone voice handles missing clips and live numbers.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
