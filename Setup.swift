import Foundation

enum Device: String, CaseIterable {
    case ps5 = "PS5", xbox = "Xbox", pc = "PC"
    var network: String {
        switch self {
        case .pc: return "Your PC can use a cable, but both must be on the same router. Turn off any VPN and avoid guest Wi-Fi."
        default: return "Your \(rawValue) can use a cable, but both must be on the same router. Avoid guest Wi-Fi."
        }
    }
}

// Where a player lands, and where each step leads. Kept apart from the screens for testing.
enum SetupStep: Int {
    case welcome, email, code, device, voice, steps, help, ready, connected

    static func first(accounts: Bool, signedIn: Bool, welcomed: Bool, device: Device?, address: String) -> SetupStep {
        if accounts ? !signedIn : !welcomed && device == nil { return .welcome }
        guard device != nil else { return .device }
        return address.isEmpty ? .steps : .ready
    }

    // Picking a voice comes once, after the first device. Live data goes ahead of it.
    static func afterDevice(live: Bool, voiceChosen: Bool, voices: Bool) -> SetupStep {
        if live { return .connected }
        return voices && !voiceChosen ? .voice : .steps
    }

    // Live data ends setup. Returning players go straight to the race.
    enum Arrival { case wait, celebrate, race }
    var arrival: Arrival {
        switch self {
        case .welcome, .email, .code, .device, .voice, .connected: return .wait
        case .steps, .help: return .celebrate
        case .ready: return .race
        }
    }
}
