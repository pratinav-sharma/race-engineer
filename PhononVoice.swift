import FluidAudio
import Foundation

// Phonon by Gradium, run on the iPhone by FluidAudio. Both are Apache 2.0.
// Nothing said in a race leaves the phone. Only the voice itself is downloaded, once.
@available(iOS 18.0, *)
final class PhononVoice: LineRenderer {
    private let engine = PocketTtsSmallManager(model: .phonon31m)

    func prepare(_ progress: @escaping @Sendable (Double) -> Void) async throws {
        try await engine.initialize { progress($0.fractionCompleted) }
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
