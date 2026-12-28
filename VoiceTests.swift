import Foundation

// Mac-only checks. No speech, microphone access, downloads or API credentials.
private final class FakeRenderer: LineRenderer, @unchecked Sendable {
    var delay = 0.0
    var fails = false
    private(set) var lines: [String] = []
    func prepare(_ progress: @escaping @Sendable (Double) -> Void) async throws { progress(1) }
    @MainActor func render(_ line: String, voice: String) async throws -> Data {
        lines.append(line)
        if fails { throw CancellationError() }
        try await Task.sleep(nanoseconds: UInt64(delay * 1e9))
        return Data(line.utf8)
    }
}

@main struct VoiceTests {
    @MainActor static func main() async throws {
        let clips = EngineerVoice.clips
        precondition(Set(clips.values).count == clips.count)
        precondition(clips["Radio check. Loud and clear."] == "radio-check")
        precondition(clips["Virtual safety car."] == "virtual-safety-car")
        precondition(clips["Planned stop this lap. Estimated rejoin P 12."] == nil)
        precondition(clips["Front wing damage. Left 18, right 0 percent."] == nil)

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent("radio-check.mp3")
        precondition(EngineerVoice.loadClip(file) == nil)
        try Data("broken".utf8).write(to: file)
        precondition(EngineerVoice.loadClip(file) == nil)
        try Data(count: 1_048_577).write(to: file)
        precondition(EngineerVoice.loadClip(file) == nil)

        // Optionally pass short and >8s MP3 fixtures to exercise AVAudioPlayer.
        if CommandLine.arguments.count == 3 {
            let short = URL(fileURLWithPath: CommandLine.arguments[1])
            let long = URL(fileURLWithPath: CommandLine.arguments[2])
            precondition(EngineerVoice.loadClip(short) != nil)
            precondition(EngineerVoice.loadClip(long) == nil)
            let link = dir.appendingPathComponent("link.mp3")
            try fm.createSymbolicLink(at: link, withDestinationURL: short)
            precondition(EngineerVoice.loadClip(link) == nil)
        }
        try await naturalVoice()
        print("Offline voice checks passed.")
    }

    @MainActor static func naturalVoice() async throws {
        precondition(Spoken.text("Estimate P12 if we box now.") == "Estimate P 12 if we box now.")
        precondition(Spoken.text("Only 1.43s behind with 40% ERS.") == "Only 1.43 seconds behind with 40 percent battery.")
        precondition(Spoken.text("Box this lap for hards.") == "Box this lap for hards.")

        let name = "VoiceTests-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        func answer(_ voice: NaturalVoice, _ line: String) async -> Data? {
            await withCheckedContinuation { next in voice.render(line, within: 0.2) { next.resume(returning: $0) } }
        }
        func settle(_ done: () -> Bool) async throws {
            for _ in 0..<100 where !done() { try await Task.sleep(nanoseconds: 20_000_000) }
            precondition(done())
        }

        let none = NaturalVoice(renderer: nil, fixedLines: [], store: store)
        precondition(none.state == .unsupported)
        let noAudio = await answer(none, "Red flag.")
        precondition(noAudio == nil)

        let fake = FakeRenderer()
        let voice = NaturalVoice(renderer: fake, fixedLines: ["Red flag."], store: store)
        let early = await answer(voice, "Red flag.")
        precondition(early == nil)
        voice.load()
        try await settle { voice.isReady && fake.lines == ["Red flag."] }
        try await Task.sleep(nanoseconds: 50_000_000)

        // Fixed calls are ready ahead and answer at once.
        var instant: Data?
        voice.render("Red flag.") { instant = $0 }
        precondition(instant == Data("Red flag.".utf8) && fake.lines.count == 1)
        let live = await answer(voice, "Lap 14, P5.")
        precondition(live == Data("Lap 14, P 5.".utf8))

        // Slow or failed speech falls back once, so a call is never lost or doubled.
        fake.delay = 0.5
        var answers = [Data?]()
        voice.render("Lap 15.", within: 0.1) { answers.append($0) }
        try await Task.sleep(nanoseconds: 800_000_000)
        precondition(answers.count == 1 && answers[0] == nil)
        fake.delay = 0
        fake.fails = true
        let failed = await answer(voice, "Lap 16.")
        precondition(failed == nil)
    }
}
