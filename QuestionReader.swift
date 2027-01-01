import Foundation

// Turns what the driver said into a query on the race data. A server model could take this
// place later: conform to the protocol and hand it to Radio.
// Use it from the main thread only, like the radio that owns it.
protocol QuestionReader: AnyObject {
    var name: String { get }
    // Nil when it can be used now, otherwise what the player can do about it. Empty if nothing.
    var problem: String? { get }
    func prepare()
    @MainActor func read(_ heard: String, after last: RaceQuery?) async -> RaceQuery?
}

enum QuestionReaders {
    static let patience = 2.0 // Seconds before the word rules answer instead.
    static func best() -> QuestionReader? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) { return PhoneReader() }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
@Generable
private enum HeardTopic: String, CaseIterable {
    case gap, closing, tireWear, tiresToFinish, tireLife, rivalTires, rivalPace
    case pitStop, racePlan, safetyCar, undercut, overcut, pitExit, rivalStop
    case rain, fuel, battery, overtakeMode, attackOrDefend, wingDamage
    case penalties, position, lapsLeft, lapTime, findTime
    case chat // Not for us. Called "unclear", it was confused with "undercut", which starts the same.
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct HeardQuestion {
    @Guide(description:"What the driver wants to know")
    var topic: HeardTopic
}

// Apple's own model. It runs on the iPhone, costs nothing and needs no signal.
@available(iOS 26.0, macOS 26.0, *)
final class PhoneReader: QuestionReader {
    let name = "Apple on-device"
    private var ready: LanguageModelSession?

    static let guide = """
    You sort radio messages from a racing driver to their race engineer during a Formula 1 race.
    Speech recognition wrote them down, so words can be wrong or missing. Pick the closest topic:
    gap: distance to another car, or my lead over one
    closing: is someone catching, or pulling away
    tireWear: condition of my tires now
    tiresToFinish: will my tires survive, hold up or last to the end, can I stay out
    tireLife: the number of laps my tires have left
    rivalTires: another car's tires
    rivalPace: another car's lap times, who is faster
    pitStop: should I pit or change tires, am I called in, or when
    racePlan: number of stops, overall plan
    safetyCar: anything about a safety car, such as whether to pit under it
    undercut, overcut: those two tactics
    pitExit: where I come out after a stop, traffic
    rivalStop: did another car stop or change tires
    rain: weather, or wet tires
    fuel: fuel
    battery: battery, energy, ERS
    overtakeMode: is overtake mode available
    attackOrDefend: should I push, attack, defend or hold
    wingDamage: damage to my car after a hit or contact
    penalties: my penalties or warnings
    position: my place in the race
    lapsLeft: laps remaining or current lap
    lapTime: my own lap times, how my last lap was
    findTime: where I lose time or am slow, how to go faster
    chat: small talk, TV commentary, or anything a race engineer would not answer
    Examples:
    "can these go all the way" -> tiresToFinish
    "why are we not boxing under the safety car" -> safetyCar
    "what's the gap between the car behind" -> gap
    "is this guy going to get me" -> closing
    "what's he running" -> rivalTires
    "what do you want for dinner" -> chat
    "what a great race this is" -> chat
    """

    var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Turn on Apple Intelligence in iPhone Settings so your engineer understands questions in your own words."
        case .unavailable(.modelNotReady):
            return "The iPhone is still downloading Apple Intelligence. Until then your engineer knows common questions only."
        default: return ""
        }
    }

    func prepare() {
        guard problem == nil, ready == nil else { return }
        let session = LanguageModelSession(instructions:Self.guide)
        session.prewarm()
        ready = session
    }

    @MainActor func read(_ heard: String, after last: RaceQuery?) async -> RaceQuery? {
        guard problem == nil else { return nil }
        // One question to a session, so earlier ones can't color the answer or fill it up.
        let session = ready ?? LanguageModelSession(instructions:Self.guide)
        ready = nil
        defer { prepare() }
        #if compiler(>=6.4)
        let settings = GenerationOptions(samplingMode:.greedy)
        #else
        let settings = GenerationOptions(sampling:.greedy)
        #endif
        let before = last.map { "The previous question was about \($0.topic.rawValue), car \($0.car.rawValue).\n" } ?? ""
        guard let found = try? await session.respond(to:before+"Driver: \(heard.prefix(200))",generating:HeardQuestion.self,includeSchemaInPrompt:false,options:settings).content,
              let topic = found.topic == .chat ? .unclear : RaceTopic(rawValue:found.topic.rawValue) else { return nil }
        return RaceQuery.settle(topic,from:heard)
    }
}
#endif
