import Foundation

// The one thing the driver should see at a glance, with its reason underneath.
struct RaceCall: Equatable {
    enum Kind {
        case box, attack, defend, hold, tires, fuel, damage, penalty
        case caution, redFlag, rain, pitLane, paused, finish, offline, waiting
    }
    let kind: Kind
    let tag: String
    let headline: String
    let reason: String

    init(_ kind: Kind, _ tag: String, _ headline: String, _ reason: String) {
        self.kind = kind
        self.tag = tag
        self.headline = headline.hasSuffix(".") ? String(headline.dropLast()) : headline
        self.reason = reason
    }

    static let waiting = RaceCall(.waiting,"No data","Waiting for the game",
                                  "Start any session and drive. Tap Offline for setup.")

    init(_ advice: Advice) {
        switch advice.move {
        case .attack: self.init(.attack,"Attack",advice.call,advice.reason)
        case .defend: self.init(.defend,"Defend",advice.call,advice.reason)
        case .protect: self.init(.defend,"Protect",advice.call,advice.reason)
        case .recharge: self.init(.hold,"Battery",advice.call,advice.reason)
        case .plan: self.init(.hold,"Pit plan",advice.call,advice.reason)
        case .clarify: self.init(.hold,"Question",advice.call,advice.reason)
        case .fuel: self.init(.fuel,"Fuel",advice.call,advice.reason)
        case .monitor: self.init(.hold,"Radio",advice.call,advice.reason)
        case .hold: self.init(.hold,"Hold",advice.call,advice.reason)
        // A prepared answer must never look like an order to stop.
        case .box, .stayOut:
            if advice.call.hasSuffix("if there's a safety car.") {
                self.init(.hold,"What if",advice.call,advice.reason)
            } else {
                self.init(advice.move == .box ? .box : .hold,advice.move == .box ? "Pit" : "Stay out",advice.call,advice.reason)
            }
        }
    }
}

// Picks the most urgent call for the current moment. Alerts stay up long enough
// to read, and a standing tactic has to settle before it replaces another.
struct CallTracker {
    private static let alertTime = 10.0
    private static let settleTime = 1.5

    private var session: UInt64?
    private var penalty = 0
    private var wing = 0
    private var alert: (call: RaceCall, until: Double)?
    private var shown: Advice?
    private var candidate: (move: Advice.Move, since: Double)?

    mutating func observe(_ b: Board, situation: RaceSituation?, advice: Advice?, pit: PitAssessment?,
                          forecast: TireForecast?, tactics: Bool, demo: Bool, at time: Double) -> RaceCall {
        guard b.connected else {
            shown = nil
            candidate = nil
            alert = nil
            guard session != nil else { return .waiting }
            return demo
                ? RaceCall(.finish,"Demo","Demo complete","Open Debrief to see how the race went.")
                : RaceCall(.offline,"No data","Signal lost",
                           "The game stopped sending data. That’s normal in menus. On track, tap Offline.")
        }
        trackAlerts(b,at:time)
        let tactic = settle(tactics && b.lapNumber > 1 ? situation?.choices(for:.battle).first : nil,at:time)

        if b.red { return RaceCall(.redFlag,"Red flag","Red flag","Session stopped. Follow the game.") }
        if b.finished {
            return RaceCall(.finish,"Finish",b.place > 0 ? "Finished P\(b.place)" : "Finished",
                            "Open Debrief to see how the race went.")
        }
        if b.paused { return RaceCall(.paused,"Paused","Paused","Paused or spectating.") }
        if b.caution == 3 { return RaceCall(.hold,"Formation","Formation lap","Calls start when the race does.") }
        // With proactive tactics off, only an answer the driver asked for shows.
        if b.caution != 0, !b.inPit, let live = tactics ? situation?.safetyCar : advice {
            let tag = b.caution == 2 ? "Virtual SC" : "Safety car"
            return RaceCall(live.move == .box ? .box : .caution,tag,live.call,live.reason)
        }
        if b.caution != 0 {
            return RaceCall(.caution,"Caution",b.caution == 2 ? (b.returning ? "VSC ending" : "Virtual safety car")
                                                             : (b.returning ? "Safety car coming in" : "Safety car"),
                            b.returning ? "Get ready for green." :
                            "Wait for green. Race strategy is paused until normal racing resumes.")
        }
        if b.inPit { return RaceCall(.pitLane,"Pit lane","In the pits","Reassess on exit.") }
        if let alert { return alert.call }
        let weather = tactics ? situation?.weather : nil
        if let weather, weather.advice.move == .box { return RaceCall(weather.advice) }
        if let advice, RaceCall(advice).kind == .box { return RaceCall(advice) }
        let dryPlan = weather?.overridesStop != true
        if dryPlan, b.racing, b.stopLap > 0, b.stopLap == b.lapNumber { return stop(pit,b) }
        if let advice { return RaceCall(advice) }
        if max(b.wingLeft,b.wingRight) >= 10 {
            return RaceCall(.damage,"Damage","Front wing damage","Left \(b.wingLeft)%, right \(b.wingRight)%.")
        }
        if let worn = tires(b,forecast) { return worn }
        if let weather, !weather.settled { return rain(weather) }
        if let tactic { return RaceCall(tactic) }
        if let weather, dryPlan == false { return rain(weather) }
        if b.rain { return RaceCall(.rain,"Rain","Rain on track","Ask “is it going to rain?” for a tire call.") }
        return standing(b,situation:situation,tactics:tactics)
    }

    private mutating func trackAlerts(_ b: Board, at time: Double) {
        let worst = max(b.wingLeft,b.wingRight)
        if session != b.session {
            session = b.session
            penalty = b.penaltySeconds
            wing = worst
            alert = nil
        }
        if let current = alert, time >= current.until { alert = nil }
        // A stale damage packet reads as no damage. Only a real reading moves the baseline.
        if b.wear != nil {
            if worst > wing {
                alert = (RaceCall(.damage,"Damage","Front wing damage","Left \(b.wingLeft)%, right \(b.wingRight)%."),
                         time+Self.alertTime)
            }
            wing = worst
        }
        if b.penaltySeconds > penalty {
            alert = (RaceCall(.penalty,"Penalty","+\(b.penaltySeconds-penalty) second penalty",
                              "Time penalties now \(b.penaltySeconds) seconds."),time+Self.alertTime)
        }
        penalty = b.penaltySeconds
    }

    private mutating func settle(_ next: Advice?, at time: Double) -> Advice? {
        guard let next, [.attack,.defend,.recharge,.protect].contains(next.move) else {
            shown = nil
            candidate = nil
            return nil
        }
        if shown?.move == next.move {
            shown = next
            candidate = nil
        } else if let waiting = candidate, waiting.move == next.move {
            if time-waiting.since >= Self.settleTime {
                shown = next
                candidate = nil
            }
        } else {
            candidate = (next.move,time)
        }
        return shown
    }

    private func rain(_ call: RainCall) -> RaceCall {
        RaceCall(.rain,call.key == .drying ? "Drying" : "Rain",call.advice.call,call.advice.reason)
    }

    private func stop(_ pit: PitAssessment?, _ b: Board) -> RaceCall {
        guard let pit else {
            return RaceCall(.box,"Pit","Box this lap"+b.planTires,b.ownPlan ? "Our race plan." : "Follow the game plan. No independent pit simulation.")
        }
        if pit.call.hasPrefix("Review") { return RaceCall(.tires,"Tires",pit.call,pit.reason) }
        let traffic = pit.call.hasSuffix("Expect traffic.") ? "Expect traffic. " : ""
        return RaceCall(.box,"Pit","Box this lap"+b.planTires,traffic+pit.reason)
    }

    private func tires(_ b: Board, _ forecast: TireForecast?) -> RaceCall? {
        // Our plan has already allowed for this wear.
        if b.staysOut, (b.wear?.max() ?? 0) < 70 { return nil }
        if let forecast {
            let remaining = b.total-b.lapNumber+1
            guard forecast.reached || (forecast.lapsLeft <= 2 && forecast.lapsLeft < remaining) else { return nil }
            return RaceCall(.tires,"Tires",forecast.summary,forecast.reason)
        }
        guard let worst = b.wear?.max(), worst >= 65 else { return nil }
        return RaceCall(.tires,"Tires","\(worst)% tire wear","Past the 65% wear planning point. Check the pit plan.")
    }

    private func standing(_ b: Board, situation: RaceSituation?, tactics: Bool) -> RaceCall {
        guard b.racing else {
            return RaceCall(.hold,"Live","Timing only","Strategy calls start in a race.")
        }
        if b.stopLap > b.lapNumber {
            let when = b.stopLap == b.lapNumber+1 ? "next lap" : "lap \(b.stopLap)"
            return RaceCall(.hold,"Pit plan","Planned stop \(when)\(b.planTires)",(b.ownPlan ? "Our" : "Game")+" plan. Ask any time for a strategy call.")
        }
        guard tactics else {
            return RaceCall(.hold,"Live","Ask for a call","Proactive tactics are off.")
        }
        let next = situation?.choices(for:.battle).first
        if let next, next.move == .hold { return RaceCall(next) }
        // A tactic that is still settling must not read as an empty road.
        if let next, next.move == .attack || next.move == .defend {
            return RaceCall(.hold,"Hold","Hold position for now","A car is close. Updating the call.")
        }
        return RaceCall(.hold,"Hold","Hold position for now","No clear attack or threat in the available data.")
    }
}

// Breaks a headline into the fewest, largest lines that fit the space.
enum Headline {
    static func fit(_ text: String, width: Double, height: Double, largest: Double = 128, smallest: Double = 30,
                    leading: Double = 0.88, measure: (String,Double) -> Double) -> (size: Double, lines: [String]) {
        let words = text.uppercased().split(separator:" ").map(String.init)
        var size = largest
        while true {
            var lines = [String]()
            for word in words {
                if let last = lines.last, measure(last+" "+word,size) <= width {
                    lines[lines.count-1] = last+" "+word
                } else {
                    lines.append(word)
                }
            }
            let fits = lines.allSatisfy { measure($0,size) <= width } && Double(lines.count)*size*leading <= height
            if fits || size <= smallest { return (size,lines) }
            size = max(smallest,size-2)
        }
    }
}
