import Foundation

enum RaceGoal: String, CaseIterable, Codable {
    case automatic = "Adaptive", attack = "Push", protect = "Protect"
}

enum StrategyTopic: String {
    case battle, energy, stop, traffic, undercut, overcut, tires, finish, wing, explain, trendAhead, trendBehind, safetyCar, rivals, rivalStop, fuel, racePlan, rain
}

struct Advice: Equatable {
    enum Move: String {
        case attack, defend, recharge, protect, hold, plan, monitor, clarify, box, stayOut, fuel
    }
    let move: Move
    let call: String
    let reason: String
    init(_ move: Move, _ call: String, _ reason: String) {
        self.move = move
        self.call = call
        self.reason = reason
    }
}

// One answer about the weather. The key names the decision, so a change of
// wording or numbers alone is never spoken again.
struct RainCall: Equatable {
    enum Key: String {
        case far, possible, likely, hold      // Dry now, rain in the forecast.
        case early, watch                     // Raining, slicks still work.
        case intermediates, wets, slicks      // Change tires.
        case right, drying, late              // Keep the tires we have.
    }
    let key: Key
    let advice: Advice
    let spoken: String
    // The dry stop plan must not name a lap while this is set.
    let overridesStop: Bool

    init(_ key: Key, _ move: Advice.Move, _ call: String, _ reason: String, say: String? = nil, overrides: Bool = true) {
        self.key = key
        advice = Advice(move,call,reason)
        spoken = say ?? call
        overridesStop = overrides
    }
    var wetTires: Bool { key == .intermediates || key == .wets }
    // Grip is changing under us, so this is no moment to attack.
    var slippery: Bool { [.early,.watch,.drying,.late].contains(key) }
    var forecast: Bool { [.far,.possible,.likely,.hold].contains(key) }
    // Nothing to act on, so attack and defend calls can take the screen.
    var settled: Bool { key == .right || (forecast && key != .hold) }
}

// Only fresh, player-specific values enter the decision. All gaps are milliseconds.
struct RaceSituation {
    let session: UInt64
    let driver, lap, position, total: Int
    let goal: RaceGoal
    var ahead, behind, charge, wing, wear, planned: Int?
    var tireAge: Int? // Laps on this dry set, when wear is known.
    var pitAdvice: PitAssessment?
    var forecast: TireForecast?
    var rivals: Advice?, rivalStop: Advice? // Neighbors' tires, and the call on their latest stop.
    var fuel: Advice?
    var safetyCar: Advice? // The live call under caution, or the prepared one while green.
    var weather: RainCall? // Set while rain, or wet weather tires, affect the race.
    var rainAnswer: Advice? // The reply to "is it going to rain?"
    var racePlan: Advice? // Our own stop count, laps and tires.
    var noMoreStops = false, staysOut = false
    var ownPlan = false // The planned lap comes from it.
    var frontCar: Int32 = 0, rearCar: Int32 = 0
    var frontTrend: GapChange?, rearTrend: GapChange?
    var caution = false, rain = false, inPit = false
    var overtake = false // 2026 cars only. Supporting detail, never a trigger.

    static func read(_ state: Race, at time: Double, goal: RaceGoal) -> RaceSituation? {
        var r = state
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0,
              r.race != 0, r.active != 0, r.paused == 0, r.red == 0,
              (1...Int32(MAX_CARS)).contains(r.pos), r.lap > 0, r.total >= r.lap else { return nil }
        var s = RaceSituation(session:r.uid, driver:Int(r.player), lap:Int(r.lap),
                              position:Int(r.pos), total:Int(r.total), goal:goal)
        s.frontCar = r.aheadCar
        s.rearCar = r.behindCar
        s.ahead = r.pos > 1 && r.gap > 0 ? Int(r.gap) : nil
        s.behind = r.behind > 0 ? Int(r.behind) : nil
        s.inPit = r.pit != 0
        s.caution = r.caution != 0
        s.rain = r.rain != 0
        if fresh(&r,7,time) != 0, modernF1(&r) != 0, (0...4_000_000).contains(r.energy) {
            s.charge = Int((r.energy / 40_000).rounded())
        }
        s.overtake = fresh(&r,16,time) != 0 && r.rules26 != 0 && (r.overtakeAllowed != 0 || r.overtakeActive != 0)
        if fresh(&r,10,time) != 0 {
            s.wing = Int(max(r.leftWing,r.rightWing))
            s.wear = Int(r.wear)
            if fresh(&r,7,time) != 0, (16...18).contains(r.compound), r.rain == 0 { s.tireAge = Int(r.age) }
        }
        if windowOK(&r,time) != 0 { s.planned = Int(r.ideal) }
        s.ownPlan = r.ownPlan != 0
        s.noMoreStops = s.ownPlan && r.ownStops == 0
        s.staysOut = r.staysOut
        return s
    }

    private var protecting: Bool { goal == .protect || (goal == .automatic && position <= 3) }
    private var finalLap: Bool { lap == total }
    private var pressure: Bool { behind.map { $0 <= 900 } ?? false }
    private var close: Bool { ahead.map { $0 <= 1000 } ?? false }
    private var deploymentReady: Bool { charge.map { $0 >= (finalLap ? 15 : protecting || rain ? 70 : 50) } ?? false }
    // Two marginal conditions together rule out a discretionary attack.
    private var tightMargin: Bool {
        guard let behind, let wear, let charge else { return false }
        // Mistakes come easily in the wet, so a pass needs a bigger cushion behind.
        if rain && behind < 2500 { return true }
        return behind < 1500 && (wear >= 55 || charge < 60)
    }
    private var risk: Bool { (wing ?? 0) >= 10 || (wear ?? 0) >= 65 }
    private var low: Bool { charge.map { $0 < 25 } ?? false }

    // Never reuse a decision across a session change, lap, stop, or position change.
    func compatible(with other: RaceSituation) -> Bool {
        session == other.session && driver == other.driver && lap == other.lap &&
        frontCar == other.frontCar && rearCar == other.rearCar &&
        position == other.position && total == other.total && goal == other.goal &&
        inPit == other.inPit && caution == other.caution && rain == other.rain &&
        planned == other.planned && weather?.key == other.weather?.key && wing == other.wing && risk == other.risk &&
        pressure == other.pressure && close == other.close && low == other.low &&
        tightMargin == other.tightMargin && deploymentReady == other.deploymentReady && (charge == nil) == (other.charge == nil) &&
        (ahead == nil) == (other.ahead == nil) && (behind == nil) == (other.behind == nil) &&
        (!protecting || ((behind ?? 0) < 2500) == ((other.behind ?? 0) < 2500))
    }

    // "Can these go all the way?" gets a yes or a no, from the wear so far on this set.
    private var finishAnswer: Advice? {
        // Our plan and the measured forecast know more than an average does.
        if noMoreStops || staysOut || forecast != nil && !caution { return nil }
        guard let wear, let tireAge, tireAge >= 2, total >= lap else { return nil }
        let left = total-lap+1 // The lap we are on may have barely begun.
        let rate = Double(wear)/Double(tireAge)
        let end = Int((Double(wear)+rate*Double(left)).rounded())
        let reason = String(format:"%d%% worn after %d laps, about %.1f points a lap, with %d to go.",wear,tireAge,rate,left)
        let stop = ownPlan ? planned.map { " The plan is still to stop \($0 == lap ? "this lap" : "on lap \($0)")." } ?? "" : ""
        if end < 65 { return Advice(.monitor,"Yes, they'll make it. About \(end) percent worn at the flag.\(stop)",reason) }
        if end < 75 { return Advice(.monitor,"Just about. Around \(end) percent worn at the flag, so look after them.\(stop)",reason) }
        return Advice(.monitor,"No. They'd be \(end >= 100 ? "finished before" : "about \(end) percent worn at") the flag. We need to stop.\(stop)",reason)
    }

    private func gap(_ ms: Int) -> String { String(format:"%.2f",Double(ms)/1000) }

    // First candidate is always the deterministic fallback. The model cannot
    // create new instructions, thresholds, predictions or telemetry values.
    func choices(for topic: StrategyTopic) -> [Advice] {
        if caution && !inPit, let safetyCar, [.battle,.stop,.safetyCar].contains(topic) {
            return [safetyCar]
        }
        if topic == .rivals {
            return [rivals ?? Advice(.hold,"No rival tire data.","Needs fresh readings for the cars around us.")]
        }
        if topic == .rain {
            return [rainAnswer ?? Advice(.hold,"No weather data.","Needs a fresh reading from an active race.")]
        }
        if topic == .fuel {
            return [fuel ?? Advice(.hold,"No fuel reading yet.","Needs fresh race data and one full green lap after lap one.")]
        }
        if !inPit, topic == .finish, let answer = finishAnswer { return [answer] }
        if caution || inPit {
            return [Advice(.hold, inPit ? "In the pits. Reassess on exit." : "Wait for green.",
                           "Race strategy is paused until normal racing resumes.")]
        }
        if topic == .racePlan {
            if let weather, weather.overridesStop { return [weather.advice] }
            return [racePlan ?? Advice(.hold,"No race plan yet."+(planned.map { " The game says lap \($0)." } ?? ""),
                                       rain ? "The plan is for dry races." : "Needs two clean laps to measure your tire wear.")]
        }
        if topic == .rivalStop {
            return [rivalStop ?? Advice(.hold,"No recent rival stop.","Nobody near us has pitted in the last few seconds.")]
        }
        if topic == .safetyCar {
            return [safetyCar ?? Advice(.hold,"No safety car plan yet.","Needs fresh dry race data.")]
        }
        if topic == .trendAhead || topic == .trendBehind {
            let front = topic == .trendAhead
            if front && position == 1 {
                return [Advice(.monitor,"You're leading.","No car ahead in the standings.")]
            }
            if let trend = front ? frontTrend : rearTrend {
                return [trend.reply(ahead:front)]
            }
            return [Advice(.monitor,"No reliable trend yet.","Need six seconds with the same active rival on this lap.")]
        }
        // The wrong tires for the track come before any other plan.
        if let weather, weather.advice.move == .box ? [.stop,.battle].contains(topic) : topic == .stop && weather.overridesStop {
            return [weather.advice]
        }
        if topic == .stop, let rivalStop, rivalStop.move == .box { return [rivalStop] }
        if [.stop,.traffic,.undercut,.overcut].contains(topic) {
            if let p = pitAdvice {
                switch topic {
                case .traffic: return [Advice(.monitor,p.trafficCall,p.trafficReason)]
                case .undercut: return [Advice(.plan,p.undercutCall,p.undercutReason)]
                case .overcut: return [Advice(.plan,p.overcutCall,p.overcutReason)]
                default: return [Advice(.plan,p.call,p.reason)]
                }
            }
            if topic != .stop || rain || finalLap {
                return [Advice(.hold,"No reliable pit comparison.","Need fresh dry racing data before the final lap.")]
            }
            if let planned {
                let when = planned == lap ? "this lap" : planned == lap+1 ? "next lap" : "lap \(planned)"
                return [Advice(.plan,"Planned stop \(when).",(ownPlan ? "Our plan." : "Game plan only.")+" Traffic and pit loss have not been simulated.")]
            }
            return [Advice(.hold,"No pit window right now.","Our own plan needs two clean laps of tire wear.")]
        }
        if topic == .tires || topic == .finish {
            if let forecast {
                let call = topic == .finish && staysOut ? "Yes. Our plan runs to the finish on these tires." : topic == .finish ? forecast.finishCall(remaining:total-lap+1) : forecast.call
                return [Advice(.monitor,call,forecast.reason)]
            }
            guard let wear else { return [Advice(.clarify,"What’s the highest wear on your dash?","No fresh tire data.")] }
            return [Advice(.monitor,"Worst wear \(wear) percent. No reliable forecast yet.",
                           "Need two consistent full dry laps between three timing line readings on this set.")]
        }
        if topic == .wing {
            guard let wing else { return [Advice(.clarify,"What wing damage does the dash show?","No fresh wing data.")] }
            return [Advice(.monitor,wing == 0 ? "No front wing damage reported." : "Wing damage \(wing) percent. Monitor handling.",
                           "Maximum front wing damage. Pace loss and repair time are unknown.")]
        }
        guard let charge else {
            return [Advice(.clarify,"What battery percentage do you see?","No fresh modern F1 energy reading.")]
        }
        if risk {
            return [Advice(.hold,"Hold position for now.","Check the car first. Wing damage \(wing ?? 0)%, worst wear \(wear ?? 0)%.")]
        }
        let save = Advice(.recharge,"Save battery this lap.","About \(charge)% ERS remaining with \(total-lap) laps after this one.")
        if low && !finalLap { return [save] }
        if low && finalLap && charge < 5 {
            return [Advice(.hold,"Hold position for now.","Final lap with very little usable ERS.")]
        }
        if pressure, let behind {
            return [Advice(.defend,"Keep battery for defense.","Car behind is \(gap(behind))s back. ERS about \(charge)%.")]
        }
        if planned == lap, weather?.overridesStop != true {
            return [Advice(.plan,"Planned stop this lap.",ownPlan ? "Our race plan." : "Follow the game plan. No independent pit simulation.")]
        }
        if protecting && (goal == .protect || position == 1 || (behind ?? 0) < 2500) {
            return [Advice(.protect,position <= 3 ? "Protect the podium." : "Hold position for now.",
                           "P\(position). \(goal == .protect ? "You requested a defensive race." : "Protect track position while on the podium.")")]
        }
        if close && weather?.slippery == true {
            return [Advice(.hold,"Hold position for now.","Grip is changing. Sort the tires out before attacking.")]
        }
        if close && deploymentReady {
            guard let behind else {
                return [Advice(.clarify,"What’s the gap behind?","Rear gap unavailable. Cannot assess the defensive risk.")]
            }
            guard wing != nil && wear != nil else {
                return [Advice(.clarify,"Is the car undamaged?","Fresh wear and wing data are missing.")]
            }
            if tightMargin {
                return [Advice(.defend,"Keep battery for defense.",
                               "Only \(gap(behind))s behind. Limited margin with \(wear ?? 0)% wear and about \(charge)% ERS.")]
            }
            if let ahead {
                let attack = Advice(.attack,"Use battery on the next straight.",
                                    "P\(position). \(gap(ahead))s ahead, \(gap(behind))s behind and about \(charge)% ERS." +
                                    (overtake ? " Overtake mode available." : ""))
                if finalLap || goal == .attack { return [attack] }
                let hold = Advice(.hold,"Hold position for now.",
                                  "Keep an ERS reserve. \(gap(behind))s behind and \(total-lap) laps after this one.")
                return [attack,hold]
            }
        }
        if position > 1 && ahead == nil {
            return [Advice(.clarify,"What’s the gap ahead?","Missing gap data is not a zero interval.")]
        }
        if !deploymentReady && !finalLap { return [save] }
        if behind == nil {
            return [Advice(.clarify,"What’s the gap behind?","No validated rear gap. Check the in-game timing display.")]
        }
        return [Advice(.hold,"Hold position for now.","P\(position). No clear attack or immediate rear threat in the available data.")]
    }
}

// Require a persistent opportunity before volunteering advice. A new query
// always uses current values, even during the unsolicited-call cooldown.
struct TacticalWatch {
    private var prior: RaceSituation?
    private var since = 0.0
    private var lastSeen = 0.0
    private var lastCall = -Double.infinity
    private var announced: Advice.Move?

    // Avoid immediately contradicting an explicit hold request with an automatic attack.
    mutating func acknowledged(at time: Double) {
        lastCall = time
    }

    mutating func observe(_ current: RaceSituation?, at time: Double, clear: Bool) -> Advice? {
        defer { prior = current; lastSeen = time }
        guard let s = current, let first = s.choices(for:.battle).first,
              [.attack,.defend,.recharge].contains(first.move), s.lap > 1 else {
            announced = nil
            since = time
            return nil
        }
        guard let old = prior, old.compatible(with:s), time-lastSeen < 0.5,
              old.choices(for:.battle).first?.move == first.move else {
            since = time
            announced = nil
            return nil
        }
        guard clear, time-since >= 3, time-lastCall >= 40, announced != first.move else { return nil }
        lastCall = time
        announced = first.move
        return first
    }
}

// A short change in the timing interval, never a lap pace or catch prediction.
enum GapChange: Equatable {
    case closing(Int), opening(Int), steady, variable  // amounts in tenths of a second

    func summary(ahead: Bool) -> String {
        let side = ahead ? "Front gap" : "Rear gap"
        switch self {
        case .closing(let n): return "\(side) closing \(n/10).\(n%10)s"
        case .opening(let n): return "\(side) opening \(n/10).\(n%10)s"
        case .steady: return "\(side) steady"
        case .variable: return "\(side) fluctuating"
        }
    }

    var short: String {
        switch self {
        case .closing(let n): return "Closing \(n/10).\(n%10)"
        case .opening(let n): return "Opening \(n/10).\(n%10)"
        case .steady: return "Steady"
        case .variable: return "Fluctuating"
        }
    }

    // Closing on the car ahead or pulling away from the one behind.
    func helps(ahead: Bool) -> Bool {
        switch self {
        case .closing: return ahead
        case .opening: return !ahead
        default: return false
        }
    }

    func sameDirection(as other: GapChange?) -> Bool {
        switch (self,other) {
        case (.closing,.closing), (.opening,.opening), (.steady,.steady), (.variable,.variable): return true
        default: return false
        }
    }

    func reply(ahead: Bool) -> Advice {
        let noun = ahead ? "Gap ahead" : "Gap behind"
        let call: String
        switch self {
        case .closing(let n), .opening(let n):
            let closing = self == .closing(n)
            let action = ahead ? (closing ? "We gained" : "We lost") : (closing ? "Car behind gained" : "Car behind lost")
            let amount = n < 10 ? "\(n) tenths" : "\(n/10) point \(n%10) seconds"
            call = "\(action) \(amount) in five seconds."
        case .steady: call = "\(noun) is steady."
        case .variable: call = "\(noun) is fluctuating."
        }
        return Advice(.monitor,call,"Compared one-second median gaps about five seconds apart for the same car.")
    }
}

struct GapHistory {
    private struct Track {
        var car: Int32 = 0
        var samples: [(time: Double, gap: Int)] = []

        mutating func record(car: Int32, gap: Int32, at time: Double) {
            guard car != 0, gap > 0 else { self = Track(); return }
            if self.car != car || samples.last.map({ time < $0.time || time - $0.time >= 0.5 }) == true {
                self = Track(car:car)
            }
            // Cap storage even at high UDP rates. Never sample a timer's cached lap packet.
            if let last = samples.last, time - last.time < 0.09 { return }
            samples.removeAll { time - $0.time > 6.1 }
            samples.append((time,Int(gap)))
        }

        func change(at time: Double) -> GapChange? {
            guard let end = samples.last?.time, let first = samples.first?.time,
                  time >= end, time-end < 0.5, end-first >= 5.9 else { return nil }
            func median(_ age: Double) -> Int? {
                let values = samples.compactMap { abs(end-$0.time-age) <= 0.5 ? $0.gap : nil }.sorted()
                return values.count >= 3 ? values[values.count/2] : nil
            }
            guard let old = median(5.5), let mid = median(3), let new = median(0.5) else { return nil }
            if mid < min(old,new)-100 || mid > max(old,new)+100 { return .variable }
            let delta = new-old
            guard abs(delta) >= 150 else { return .steady }
            let tenths = (abs(delta)+50)/100
            return delta < 0 ? .closing(tenths) : .opening(tenths)
        }
    }

    private var front = Track(), rear = Track()
    private var previous: RaceSituation?

    mutating func record(_ r: Race, at time: Double) {
        guard let s = RaceSituation.read(r,at:time,goal:.automatic), !s.inPit, !s.caution else {
            self = GapHistory()
            return
        }
        if let old = previous, old.session != s.session || old.driver != s.driver ||
            old.position != s.position || old.lap != s.lap || old.rain != s.rain {
            self = GapHistory()
        }
        previous = s
        front.record(car:r.aheadCar,gap:r.gap,at:time)
        rear.record(car:r.behindCar,gap:r.behind,at:time)
    }

    func changes(at time: Double) -> (ahead: GapChange?, behind: GapChange?) {
        (front.change(at:time),rear.change(at:time))
    }
}
