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

    func render(_ line: String, voice: String) async throws -> Data {
        // A fixed seed makes a line sound the same every time.
        try await engine.synthesize(text: line, voice: voice, seed: 7)
    }
}

func naturalRenderer() -> LineRenderer? {
    if #available(iOS 18.0, *) { return PhononVoice() }
    return nil
}
