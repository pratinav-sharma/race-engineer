import Foundation

enum RaceGoal: String, CaseIterable {
    case automatic = "Adaptive", attack = "Push", protect = "Protect"
}

enum StrategyTopic: String {
    case battle, energy, stop, tires, wing, explain
}

struct Advice: Equatable {
    enum Move: String {
        case attack, defend, recharge, protect, hold, plan, monitor, clarify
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

// Only fresh, player-specific values enter the decision. All gaps are milliseconds.
struct RaceSituation {
    let session: UInt64
    let driver, lap, position, total: Int
    let goal: RaceGoal
    var ahead, behind, charge, wing, wear, planned: Int?
    var caution = false, rain = false, inPit = false

    static func read(_ state: Race, at time: Double, goal: RaceGoal) -> RaceSituation? {
        var r = state
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0,
              r.race != 0, r.active != 0, r.paused == 0, r.red == 0,
              (1...22).contains(r.pos), r.lap > 0, r.total >= r.lap else { return nil }
        var s = RaceSituation(session:r.uid, driver:Int(r.player), lap:Int(r.lap),
                              position:Int(r.pos), total:Int(r.total), goal:goal)
        s.ahead = r.pos > 1 && r.gap > 0 ? Int(r.gap) : nil
        s.behind = r.behind > 0 ? Int(r.behind) : nil
        s.inPit = r.pit != 0
        s.caution = r.caution != 0
        s.rain = r.rain != 0
        if fresh(&r,7,time) != 0, r.formula == 0, (0...4_000_000).contains(r.energy) {
            s.charge = Int((r.energy / 40_000).rounded())
        }
        if fresh(&r,10,time) != 0 {
            s.wing = Int(max(r.leftWing,r.rightWing))
            s.wear = Int(r.wear)
        }
        if windowOK(&r,time) != 0 { s.planned = Int(r.ideal) }
        return s
    }

    private var protecting: Bool { goal == .protect || (goal == .automatic && position <= 3) }
    private var finalLap: Bool { lap == total }
    private var pressure: Bool { behind.map { $0 <= 900 } ?? false }
    private var close: Bool { ahead.map { $0 <= 1000 } ?? false }
    private var deploymentReady: Bool { charge.map { $0 >= (finalLap ? 15 : protecting ? 70 : 50) } ?? false }
    // Two marginal conditions together rule out a discretionary attack.
    private var tightMargin: Bool {
        guard let behind, let wear, let charge else { return false }
        return behind < 1500 && (wear >= 55 || charge < 60)
    }
    private var risk: Bool { (wing ?? 0) >= 10 || (wear ?? 0) >= 65 }
    private var low: Bool { charge.map { $0 < 25 } ?? false }

    // Never reuse a decision across a session change, lap, stop, or position change.
    func compatible(with other: RaceSituation) -> Bool {
        session == other.session && driver == other.driver && lap == other.lap &&
        position == other.position && total == other.total && goal == other.goal &&
        inPit == other.inPit && caution == other.caution && rain == other.rain &&
        planned == other.planned && wing == other.wing && risk == other.risk &&
        pressure == other.pressure && close == other.close && low == other.low &&
        tightMargin == other.tightMargin && deploymentReady == other.deploymentReady && (charge == nil) == (other.charge == nil) &&
        (ahead == nil) == (other.ahead == nil) && (behind == nil) == (other.behind == nil) &&
        (!protecting || ((behind ?? 0) < 2500) == ((other.behind ?? 0) < 2500))
    }

    private func gap(_ ms: Int) -> String { String(format:"%.2f",Double(ms)/1000) }

    // First candidate is always the deterministic fallback. The model cannot
    // create new instructions, thresholds, predictions or telemetry values.
    func choices(for topic: StrategyTopic) -> [Advice] {
        if caution || inPit {
            return [Advice(.hold, inPit ? "In the pits. Reassess on exit." : "Wait for green.",
                           "Race strategy is paused until normal racing resumes.")]
        }
        if topic == .stop {
            if let planned {
                let when = planned == lap ? "this lap" : planned == lap+1 ? "next lap" : "lap \(planned)"
                return [Advice(.plan,"Planned stop \(when).","Game plan only. Traffic and pit loss have not been simulated.")]
            }
            return [Advice(.clarify,"What lap does the game suggest?","No valid stop window. Check the in-game plan.")]
        }
        if topic == .tires {
            guard let wear else { return [Advice(.clarify,"What’s the highest wear on your dash?","No fresh tire data.")] }
            return [Advice(.monitor,"Worst wear \(wear) percent. Check the pit plan.",
                           "A single reading cannot establish remaining tire life.")]
        }
        if topic == .wing {
            guard let wing else { return [Advice(.clarify,"What wing damage does the dash show?","No fresh wing data.")] }
            return [Advice(.monitor,wing == 0 ? "No front wing damage reported." : "Wing damage \(wing) percent. Monitor handling.",
                           "Maximum front wing damage. Pace loss and repair time are unknown.")]
        }
        if rain { return [Advice(.hold,"Hold position for now.","Wet conditions. Dry attack thresholds are disabled.")] }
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
        if planned == lap {
            return [Advice(.plan,"Planned stop this lap.","Follow the game plan. No independent pit simulation.")]
        }
        if protecting && (goal == .protect || position == 1 || (behind ?? 0) < 2500) {
            return [Advice(.protect,position <= 3 ? "Protect the podium." : "Hold position for now.",
                           "P\(position). \(goal == .protect ? "You requested a defensive race." : "Protect track position while on the podium.")")]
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
                                    "P\(position). \(gap(ahead))s ahead, \(gap(behind))s behind and about \(charge)% ERS.")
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
