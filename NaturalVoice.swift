import AVFoundation
import Combine
import Network

// Turns one radio line into sound, handed over in short pieces as it is made. Any other speech engine, on the iPhone or
// on a server, can replace the current one by adopting this.
protocol LineRenderer: AnyObject, Sendable {
    // Loads the voice, downloading what is missing. Progress runs from 0 to 1. With `verify`,
    // the files on the iPhone may be incomplete and must be checked first.
    func prepare(verify: Bool, _ progress: @escaping @Sendable (Double) -> Void) async throws
    // Deletes the voice, but only if a new copy can be fetched right now.
    func discard() async throws
    // Mono samples at NaturalVoice.sampleRate.
    func stream(_ line: String, voice: String, _ audio: @escaping @MainActor ([Float]) -> Void) async throws
}

struct NaturalSpeaker: Identifiable, Equatable {
    let id: String
    let name: String
    let style: String
    // British men from Phonon's catalog. The first is the default.
    static let all = [("Hugh", "Soft and close"), ("Edwin", "Efficient and firm"), ("Teddy", "Sparky and quick"),
                      ("Alfie", "Punchy and crisp"), ("Spencer", "Light and patient"), ("Toby", "Sparky and direct")].map {
        NaturalSpeaker(id: "en_gb_" + $0.0, name: $0.0, style: $0.1)
    }
}

enum Spoken {
    // Screen shorthand reads badly aloud, so spell it out for the voice.
    static func text(_ line: String) -> String {
        let rules = [
            (#"\bP ?(\d+)\b"#, "P $1"),
            (#"(\d)s\b"#, "$1 seconds"),
            (#"(\d)%"#, "$1 percent"),
            (#"\b([Aa])n ERS\b"#, "$1 battery"),
            (#"\bERS\b"#, "battery")
        ]
        return rules.reduce(line) {
            $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression)
        }
    }
}

// Used from the main thread only, like the radio that owns it.
final class NaturalVoice: ObservableObject {
    enum State: Equatable { case unsupported, waiting, downloading(Double), loading, ready, failed }

    static let sampleRate = 24_000.0
    // The iPhone voice takes over a call that hasn't started, or finished being made, by then.
    static let startLimit = 1.5
    static let endLimit = 8.0
    // Sound held back before a line starts, so an uneven start doesn't cause a gap.
    static let headStart = 0.25
    static let downloadMB = 171
    private static let installedKey = "naturalVoiceInstalled"

    @Published private(set) var state: State
    @Published var speaker: String {
        didSet {
            guard speaker != oldValue else { return }
            store.set(speaker, forKey: "naturalSpeaker")
            clips.removeAll()
            warm()
        }
    }
    private let renderer: LineRenderer?
    private let store: UserDefaults
    private let fixedLines: [String]
    private var clips: [String:[Float]] = [:]
    private var current: Task<Void,Never>?
    private var warming: Task<Void,Never>?
    private var monitor: NWPathMonitor?
    // Loads that failed in a row since the app opened. After two, the files are taken as damaged.
    private var failures = 0
    private let retryDelay: Double

    init(renderer: LineRenderer?, fixedLines: [String], store: UserDefaults = .standard, retryDelay: Double = 2) {
        self.retryDelay = retryDelay
        self.renderer = renderer
        self.fixedLines = fixedLines
        self.store = store
        state = renderer == nil ? .unsupported : .waiting
        let saved = store.string(forKey: "naturalSpeaker") ?? ""
        speaker = NaturalSpeaker.all.contains { $0.id == saved } ? saved : NaturalSpeaker.all[0].id
    }

    var isReady: Bool { state == .ready }

    // Loads a voice that is already here. Otherwise downloads it, but never on mobile data unasked.
    func start() {
        if state == .failed { state = .waiting }
        guard state == .waiting, monitor == nil else { return }
        if store.bool(forKey: Self.installedKey) && failures < 2 { load(); return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied, !path.isExpensive, !path.isConstrained else { return }
            self?.load()
        }
        monitor.start(queue: .main)
    }

    func load() {
        guard let renderer, state == .waiting || state == .failed else { return }
        monitor?.cancel()
        monitor = nil
        let installed = store.bool(forKey: Self.installedKey)
        let replace = installed && failures > 1
        state = installed && !replace ? .loading : .downloading(0)
        Task { @MainActor [weak self] in
            do {
                if replace {
                    try await renderer.discard()
                    self?.store.removeObject(forKey: Self.installedKey)
                }
                try await renderer.prepare(verify: !installed || replace) { value in
                    DispatchQueue.main.async {
                        guard let self, case .downloading = self.state else { return }
                        self.state = value < 1 ? .downloading(value) : .loading
                    }
                }
                guard let self else { return }
                self.failures = 0
                self.store.set(true, forKey: Self.installedKey)
                self.state = .ready
                self.warm()
            } catch {
                guard let self else { return }
                self.failures += 1
                // One failure may be a passing one, such as low memory, so keep the files and try again.
                if installed && self.failures == 1 { try? await Task.sleep(nanoseconds: UInt64(self.retryDelay*1e9)) }
                self.state = .failed
                if installed && self.failures == 1 { self.load() }
            }
        }
    }

    // Prepare the fixed calls ahead, so a safety car call starts without any delay.
    private func warm() {
        warming?.cancel()
        guard isReady, let renderer else { return }
        let voice = speaker
        warming = Task { @MainActor [weak self] in
            for line in self?.fixedLines ?? [] {
                var clip: [Float] = []
                do { try await renderer.stream(Spoken.text(line), voice: voice) { clip += $0 } } catch { continue }
                guard !Task.isCancelled else { return }
                self?.clips[line] = clip
            }
        }
    }

    // The sound of a fixed line, if it is ready.
    func prepared(_ line: String) -> [Float]? { isReady ? clips[line] : nil }

    func cancel() {
        current?.cancel()
        current = nil
    }

    // Everything happens on the main thread. After the pieces of audio, `end` is called
    // exactly once. False means the line is incomplete and the iPhone voice should say it.
    func stream(_ line: String, startLimit: Double = startLimit, endLimit: Double = endLimit,
                audio: @escaping ([Float]) -> Void, end: @escaping (Bool) -> Void) {
        cancel()
        guard isReady, let renderer else { end(false); return }
        if let clip = clips[line] { audio(clip); end(true); return }
        let voice = speaker
        var heard = 0, ended = false
        let headStart = Int(Self.headStart*Self.sampleRate)
        let finish: (Bool) -> Void = { whole in
            guard !ended else { return }
            ended = true
            end(whole)
        }
        let task = Task { @MainActor in
            do {
                try await renderer.stream(Spoken.text(line), voice: voice) { samples in
                    guard !ended, !samples.isEmpty else { return }
                    heard += samples.count
                    audio(samples)
                }
                finish(heard > 0 && !Task.isCancelled)
            } catch { finish(false) }
        }
        current = task
        DispatchQueue.main.asyncAfter(deadline: .now() + startLimit) {
            // Playback begins with the head start, not with the first piece.
            if !ended && heard < headStart { finish(false); task.cancel() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + endLimit) {
            if !ended { finish(false); task.cancel() }
        }
    }
}

// Plays one line while the rest of it is still being made. Main thread only.
final class LinePlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: NaturalVoice.sampleRate, channels: 1)!
    private let done: (Bool) -> Void
    private var watchers: [NSObjectProtocol] = []
    private var queued = 0
    private var waiting = 0
    private var complete = false
    private var over = false
    private var held = false
    private var heldSince = 0.0
    private var lost = 0.0 // Time spent paused since the end was last worked out.

    // `done` is called once, with false if the line should be said again, for example after a
    // headphone change. A phone call or Siri ends the line for good.
    init(_ done: @escaping (Bool) -> Void) {
        self.done = done
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    func add(_ samples: [Float]) {
        guard !over, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        queued += samples.count
        waiting += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.over else { return }
                self.waiting -= 1
                guard self.waiting == 0 else { return }
                if self.complete { self.close(true) } else { self.expectMore() }
            }
        }
        if Double(queued) >= NaturalVoice.sampleRate*NaturalVoice.headStart { play() }
    }

    func finish() {
        guard !over else { return }
        complete = true
        if waiting == 0 { close(queued > 0); return }
        play()
        // The system may never report the end. Don't let that silence the radio.
        expire(after: Double(queued)/NaturalVoice.sampleRate + 1)
    }

    private func expire(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.over else { return }
            let more = self.held ? 1 : self.lost
            guard more > 0 else { self.close(true); return }
            if !self.held { self.lost = 0 }
            self.expire(after: more)
        }
    }

    // Pause for the spotter. The line keeps being made meanwhile.
    func hold() {
        guard !held else { return }
        held = true
        heldSince = ProcessInfo.processInfo.systemUptime
        if engine.isRunning { node.pause() }
    }

    func release() {
        guard held, !over else { return }
        held = false
        lost += ProcessInfo.processInfo.systemUptime - heldSince
        if engine.isRunning { node.play(); return }
        if complete || Double(queued) >= NaturalVoice.sampleRate*NaturalVoice.headStart { play() }
    }

    // The line ran dry before it was complete. Give up if nothing follows.
    private func expectMore() {
        let had = queued
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.complete, self.queued == had else { return }
            self.close(false)
        }
    }

    func stop() {
        guard !over else { return }
        over = true
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        node.stop()
        engine.stop()
    }

    private func play() {
        guard !over, !held, !engine.isRunning else { return }
        do { try engine.start() } catch {
            // Report later, never from inside the caller's own call.
            DispatchQueue.main.async { [weak self] in self?.close(false) }
            return
        }
        let center = NotificationCenter.default
        watchers = [center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.close(false)
        }]
        #if os(iOS)
        watchers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if kind == AVAudioSession.InterruptionType.began.rawValue { self?.close(true) }
        })
        watchers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.close(true)
        })
        #endif
        node.play()
    }

    private func close(_ whole: Bool) {
        guard !over else { return }
        stop()
        done(whole)
    }
}

// Plays the spotter's prepared calls on an engine that is already running. Main thread only.
final class SpotPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: NaturalVoice.sampleRate, channels: 1)!
    private var turn = 0

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    var isRunning: Bool { engine.isRunning }

    // Also recovers after a headphone change, which stops the engine.
    @discardableResult func start() -> Bool {
        if !engine.isRunning { try? engine.start() }
        return engine.isRunning
    }

    func stop() {
        turn += 1
        node.stop()
        engine.stop()
    }

    // Replaces a call that is still playing. False means nothing was played.
    func play(_ samples: [Float], _ done: @escaping () -> Void) -> Bool {
        guard start(), !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return false }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        turn += 1
        let current = turn
        let end: () -> Void = { [weak self] in
            guard let self, self.turn == current else { return }
            self.turn += 1
            done()
        }
        node.stop()
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in DispatchQueue.main.async(execute: end) }
        node.play()
        // The system may never report the end.
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(samples.count)/NaturalVoice.sampleRate + 0.5, execute: end)
        return true
    }
}
