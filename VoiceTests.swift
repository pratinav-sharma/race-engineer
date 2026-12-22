import Foundation

// Mac-only checks. No speech, microphone access, downloads or API credentials.
@main struct VoiceTests {
    static func main() throws {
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
        print("Offline voice checks passed.")
    }
}
