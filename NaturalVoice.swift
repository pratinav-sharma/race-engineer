import AVFoundation
import Network
import SwiftUI

// Turns one radio line into WAV audio. Any other speech engine, on the iPhone or
// on a server, can replace the current one by adopting this.
protocol LineRenderer: AnyObject, Sendable {
    // Gets the voice onto the iPhone if needed and loads it. Progress runs from 0 to 1.
    func prepare(_ progress: @escaping @Sendable (Double) -> Void) async throws
    func render(_ line: String, voice: String) async throws -> Data
}

struct NaturalSpeaker: Identifiable, Equatable {
    let id: String
    let name: String
    // British men from Phonon's catalog. The first is the default.
    static let all = ["Hugh", "Edwin", "Teddy", "Alfie", "Spencer", "Toby"].map {
        NaturalSpeaker(id: "en_gb_" + $0, name: $0)
    }
}

enum Spoken {
    // Screen shorthand reads badly aloud, so spell it out for the voice.
    static func text(_ line: String) -> String {
        let rules = [
            (#"\bP ?(\d+)\b"#, "P $1"),
            (#"(\d)s\b"#, "$1 seconds"),
            (#"(\d)%"#, "$1 percent"),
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

    // A call that takes longer than this is spoken by the iPhone voice instead.
    static let deadline = 1.5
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
    private var clips: [String:Data] = [:]
    private var warming: Task<Void,Never>?
    private var monitor: NWPathMonitor?

    init(renderer: LineRenderer?, fixedLines: [String], store: UserDefaults = .standard) {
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
        if store.bool(forKey: Self.installedKey) { load(); return }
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
        state = store.bool(forKey: Self.installedKey) ? .loading : .downloading(0)
        Task { @MainActor [weak self] in
            do {
                try await renderer.prepare { value in
                    DispatchQueue.main.async {
                        guard let self, case .downloading = self.state else { return }
                        self.state = value < 1 ? .downloading(value) : .loading
                    }
                }
                guard let self else { return }
                self.store.set(true, forKey: Self.installedKey)
                self.state = .ready
                self.warm()
            } catch {
                self?.state = .failed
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
                guard !Task.isCancelled else { return }
                let clip = try? await renderer.render(Spoken.text(line), voice: voice)
                guard !Task.isCancelled else { return }
                self?.clips[line] = clip
            }
        }
    }

    // Calls back exactly once on the main thread. Nil means use the iPhone voice.
    func render(_ line: String, within limit: Double = deadline, _ done: @escaping (Data?) -> Void) {
        guard isReady, let renderer else { done(nil); return }
        if let clip = clips[line] { done(clip); return }
        let voice = speaker
        var answered = false
        let answer: (Data?) -> Void = { data in
            guard !answered else { return }
            answered = true
            done(data)
        }
        let task = Task { @MainActor in
            answer(try? await renderer.render(Spoken.text(line), voice: voice))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) {
            task.cancel()
            answer(nil)
        }
    }
}
