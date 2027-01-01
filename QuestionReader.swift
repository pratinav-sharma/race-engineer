import Foundation

// Turns what the driver said into a query on the race data. A server model could take this
// place later: conform to the protocol and hand it to Radio.
protocol QuestionReader: AnyObject {
    var name: String { get }
    // Nil when it can be used now, otherwise what the player can do about it. Empty if nothing.
    var problem: String? { get }
    func prepare()
    func read(_ heard: String, after last: RaceQuery?) async -> RaceQuery?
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
    case penalties, position, lapsLeft, lapTime, findTime, unclear
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
private enum HeardCar: String, CaseIterable { case none, ahead, behind, leader }

@available(iOS 26.0, macOS 26.0, *)
@Generable
private struct HeardQuestion {
    @Guide(description:"What the driver wants to know")
    var topic: HeardTopic
    @Guide(description:"Which other car the question is about, or none")
    var car: HeardCar
    @Guide(description:"True only if the driver asks why")
    var why: Bool
}

// Apple's own model. It runs on the iPhone, costs nothing and needs no signal.
@available(iOS 26.0, macOS 26.0, *)
final class PhoneReader: QuestionReader {
    let name = "Apple on-device"
    private var ready: LanguageModelSession?

    static let guide = """
    You sort radio messages from a racing driver to their race engineer during a Formula 1 race.
    Speech recognition wrote them down, so words can be wrong or missing. Pick the closest topic:
    gap: distance in time to another car
    closing: is someone catching, or pulling away
    tireWear: condition of my tires now
    tiresToFinish: can my tires last to the end of the race
    tireLife: how many more laps my tires have
    rivalTires: another car's tires
    rivalPace: another car's lap times, who is faster
    pitStop: should I pit, or when
    racePlan: number of stops, overall plan
    safetyCar: anything about a safety car, such as whether to pit under it
    undercut, overcut: those two tactics
    pitExit: where I come out after a stop, traffic
    rivalStop: did another car pit
    rain: weather, or wet tires
    fuel: fuel
    battery: battery, energy, ERS
    overtakeMode: is overtake mode available
    attackOrDefend: should I push, attack, defend or hold
    wingDamage: damage to my car
    penalties: my penalties or warnings
    position: my place in the race
    lapsLeft: laps remaining or current lap
    lapTime: my own lap times
    findTime: where I lose time, how to go faster
    unclear: not a question for a race engineer
    Examples:
    "can these go all the way" -> tiresToFinish, none, false
    "why are we not boxing under the safety car" -> safetyCar, none, true
    "what's the gap between the car behind" -> gap, behind, false
    "is this guy going to get me" -> closing, behind, false
    "what's he running" -> rivalTires, ahead, false
    "how far off the lead am I" -> gap, leader, false
    "what do you want for dinner" -> unclear, none, false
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

    func read(_ heard: String, after last: RaceQuery?) async -> RaceQuery? {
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
        guard let found = try? await session.respond(to:before+"Driver: \(heard.prefix(200))",generating:HeardQuestion.self,options:settings).content,
              let topic = RaceTopic(rawValue:found.topic.rawValue), let car = RaceQuery.Car(rawValue:found.car.rawValue) else { return nil }
        return RaceQuery(topic,car,why:found.why)
    }
}
#endif
