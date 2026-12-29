import FluidAudio
import Foundation

// Phonon by Gradium, run on the iPhone by FluidAudio. Both are Apache 2.0.
// Nothing said in a race leaves the phone. Only the voice itself is downloaded, once.
@available(iOS 18.0, *)
final class PhononVoice: LineRenderer {
    private let engine = PocketTtsSmallManager(model: .phonon31m)

    func prepare(verify: Bool, _ progress: @escaping @Sendable (Double) -> Void) async throws {
        if verify { try Self.recheck() }
        try await engine.initialize { progress($0.fractionCompleted) }
    }

    // FluidAudio takes a pack with this file and a few others as complete, even if the download
    // stopped before the model weights. Without it, every file is checked and only gaps are fetched.
    private static func recheck() throws {
        let marker = try TtsCacheDirectory.ensure()
            .appendingPathComponent(PocketTtsConstants.defaultModelsSubdirectory)
            .appendingPathComponent(Repo.pocketTts.folderName)
            .appendingPathComponent(PocketTtsSmallModel.phonon31m.repoSubdirectory)
            .appendingPathComponent("arch.json")
        if FileManager.default.fileExists(atPath: marker.path) { try FileManager.default.removeItem(at: marker) }
    }

    func stream(_ line: String, voice: String, _ audio: @escaping @MainActor ([Float]) -> Void) async throws {
        // A fixed seed makes a line sound the same every time. Cancelling the task stops the engine.
        for try await frame in try await engine.synthesizeStreaming(text: line, voice: voice, seed: 7) {
            await audio(frame.samples)
        }
    }
}

func naturalRenderer() -> LineRenderer? {
    if #available(iOS 18.0, *) { return PhononVoice() }
    return nil
}
