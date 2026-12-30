import Foundation

// Mac-only checks. No speech, microphone access, downloads or API credentials.
private final class FakeRenderer: LineRenderer, @unchecked Sendable {
    var delay = 0.0
    var fails = false
    private(set) var lines: [String] = []
    var breaks = 0
    var offline = false
    private(set) var discards = 0
    @MainActor func discard() async throws {
        if offline { throw CancellationError() }
        discards += 1
    }
    private(set) var checks: [Bool] = []
    @MainActor func prepare(verify: Bool, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        checks.append(verify)
        if breaks > 0 { breaks -= 1; throw CancellationError() }
        progress(1)
    }
    var stalls = false
    // Sends two samples: the length of the line, then a zero.
    @MainActor func stream(_ line: String, voice: String, _ audio: @escaping @MainActor ([Float]) -> Void) async throws {
        lines.append(line)
        if fails { throw CancellationError() }
        try await Task.sleep(nanoseconds: UInt64(delay * 1e9))
        audio([Float(line.count)])
        if stalls { try await Task.sleep(nanoseconds: 2_000_000_000) }
        audio([0])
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
        precondition(Spoken.text("Keep an ERS reserve.") == "Keep a battery reserve.")
        precondition(Spoken.text("Box this lap for hards.") == "Box this lap for hards.")

        let name = "VoiceTests-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        // Nil when the iPhone voice has to say the line.
        func answer(_ voice: NaturalVoice, _ line: String) async -> [Float]? {
            var heard: [Float] = []
            return await withCheckedContinuation { next in
                voice.stream(line, startLimit: 0.2, endLimit: 0.4, audio: { heard += $0 }) { next.resume(returning: $0 ? heard : nil) }
            }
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
        var instant: [Float] = []
        var whole = false
        voice.stream("Red flag.", audio: { instant += $0 }) { whole = $0 }
        precondition(whole && instant == [9,0] && fake.lines.count == 1)
        // The spotter takes prepared sound only, without the silence before the word.
        precondition(voice.prepared("Red flag.") == [9,0] && voice.prepared("Car left.") == nil)
        precondition(EngineerVoice.trimmed([Float](repeating: 0, count: 1000) + [0.5,0]).count == 242)
        let quiet = [Float](repeating: 0, count: 24_000)
        precondition(EngineerVoice.trimmed(quiet + [0.5] + quiet).count == 240 + 2400)
        precondition(EngineerVoice.trimmed([0,0]) == [0,0])
        let live = await answer(voice, "Lap 14, P5.")
        precondition(live == [12,0] && fake.lines.last == "Lap 14, P 5.")

        // Slow, stalled or failed speech falls back exactly once, so a call is never lost.
        fake.delay = 0.5
        var ends: [Bool] = []
        voice.stream("Lap 15.", startLimit: 0.1, audio: { _ in preconditionFailure() }) { ends.append($0) }
        try await Task.sleep(nanoseconds: 800_000_000)
        precondition(ends == [false])
        fake.delay = 0
        fake.stalls = true
        let stalled = await answer(voice, "Lap 16.")
        precondition(stalled == nil)
        // A first scrap of sound is not a start, because playback waits for more.
        ends = []
        voice.stream("Lap 16.", startLimit: 0.1, audio: { _ in }) { ends.append($0) }
        try await settle { ends == [false] }
        fake.stalls = false
        fake.fails = true
        let failed = await answer(voice, "Lap 17.")
        precondition(failed == nil)

        // A voice that fails once loads again from the same files.
        precondition(fake.checks == [true])
        let shaky = FakeRenderer()
        shaky.breaks = 1
        let second = NaturalVoice(renderer: shaky, fixedLines: [], store: store, retryDelay: 0)
        second.start()
        try await settle { second.isReady }
        precondition(shaky.checks == [false,false] && shaky.discards == 0)

        // Failing twice means damage. The files go only once a new copy can be fetched.
        let broken = FakeRenderer()
        broken.breaks = 2
        broken.offline = true
        let later = NaturalVoice(renderer: broken, fixedLines: [], store: store, retryDelay: 0)
        later.load()
        try await settle { later.state == .failed && broken.checks.count == 2 }
        later.load()
        try await Task.sleep(nanoseconds: 100_000_000)
        precondition(later.state == .failed && broken.discards == 0 && broken.checks == [false,false])
        broken.offline = false
        later.load()
        try await settle { later.isReady }
        precondition(broken.discards == 1 && broken.checks == [false,false,true])
    }
}
