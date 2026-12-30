import Foundation

// Measures our own burn from the tank at each timing line and compares it with the
// laps left. The game's fuel figure stands in until enough clean laps are measured.
struct FuelWatch {
    static let reminder = 3      // Laps between reminders while still short.
    static let closing = 5       // Laps left when a healthy margin is worth saying once.

    // The tank as we started a lap, and what the lap before it burned if it was clean.
    private struct Line { let lap: Int, tank, dash, at: Double, wet: Bool, burn: Double? }
    private struct Estimate {
        let left: Int            // Laps to drive, counting this one from its start.
        let tank, rate, margin: Double
        let laps: Int            // Clean laps behind the rate.
        let proven: Bool         // The rate holds only laps driven since our last fuel call.
        // Lap-to-lap burn varies, so an early estimate needs a clearer shortfall.
        var short: Bool { margin < -min(0.5,0.02*Double(left)) }
    }

    private var session: UInt64 = 0
    private var driver: Int32 = 0
    private var lines = [Line]()
    private var lap = 0
    private var clean = false, wet = false
    private var crossing: (time: Double, frame: UInt32)?
    private var tank = 0.0
    private var last = 0.0
    private var down = 0         // Laps behind the leader, kept once they take the flag.
    private var absolute = false // The dash figure counts all laps in the tank, not the spare.

    private var spokenLap = 0
    private var pace: Double?    // Burn before we asked for saving. Set while saving.
    private var since = 0        // The first line whose burn reflects that request.
    private var settled = false, cleared = false

    var saving: Bool { pace != nil }

    mutating func observe(_ state: Race, packet: Int, event: Int32, at time: Double) {
        var r = state
        if session != r.uid || driver != r.player {
            self = FuelWatch()
            session = r.uid
            driver = r.player
        }
        guard packet == 2 || packet == 7 || event == CANCEL_CALL,
              fresh(&r,1,time) != 0, fresh(&r,2,time) != 0,
              r.race != 0, r.active != 0, r.lap > 0 else { return }
        let now = Int(r.lap)
        let gap = time-last
        last = time
        if packet == 2 { trackLeader(r) }
        if now != lap {
            if now < lap {
                // A flashback. Earlier lines still stand, but this lap can't be measured.
                lines.removeAll { $0.lap > now }
                spokenLap = min(spokenLap,now)
                since = min(since,now+1)
                clean = false
                crossing = nil
            } else {
                // Joining mid-lap, or losing the signal over the line, is not a crossing.
                let seen = packet == 2 && lap > 0 && now == lap+1 && gap >= 0 && gap < 1
                if !seen { clean = false }
                crossing = seen ? (time,r.frame.2) : nil
            }
            lap = now
        }
        // Laps behind a safety car, through the pits or replayed burn a different amount.
        let slow = r.caution != 0 || r.red != 0 || r.pit != 0 || (packet == 3 && event == CANCEL_CALL)
        guard packet == 7 else {
            if slow { clean = false }
            return
        }
        let fuel = Double(r.fuelTank)
        if fuel > tank+0.05 { clean = false }
        tank = fuel
        if let start = crossing, r.frame.7 >= start.frame {
            crossing = nil
            if time-start.time <= 1, fuel > 0 {
                var burn: Double?
                if clean, wet == (r.rain != 0), now > 2, let last = lines.last, last.lap == now-1 { burn = last.tank-fuel }
                if let old = lines.last, old.wet != (r.rain != 0) { pace = nil; settled = false }
                lines.append(Line(lap:now,tank:fuel,dash:Double(r.fuel),at:time,wet:r.rain != 0,burn:burn))
                if lines.count > 12 { lines.removeFirst() }
                if let e = estimate(r), e.left > 2 {
                    let dash = Double(r.fuel)
                    absolute = abs(dash-e.tank/e.rate) < abs(dash-e.margin)
                }
            }
            clean = true
            wet = r.rain != 0
        }
        if slow || wet != (r.rain != 0) { clean = false }
    }

    // A lapped car takes the flag early, so those laps need no fuel.
    private func lapsLeft(_ r: Race) -> Int { max(1,Int(r.total-r.lap)+1-down) }

    private mutating func trackLeader(_ state: Race) {
        var r = state
        guard let leader = (0..<Int32(MAX_CARS)).map({ carAt(&r,$0) }).first(where: { $0.active != 0 && $0.position == 1 })
        else { return }
        let laps = Double(leader.distance-carAt(&r,r.player).distance)/Double(max(1,r.trackLength))
        // Never trust a distance from the network. A bad value must not reach Int().
        down = r.trackLength > 0 && laps.isFinite && laps >= 0 && laps < Double(r.total) ? Int(laps) : 0
    }

    private func estimate(_ r: Race) -> Estimate? {
        guard session == r.uid, let line = lines.last, line.lap == Int(r.lap), r.total >= r.lap else { return nil }
        let same = lines.filter { $0.wet == line.wet && $0.burn != nil }
        // While saving, only laps since the request show whether it is working.
        let recent = saving ? same.filter { $0.lap >= since } : []
        let burns = (recent.isEmpty ? same.suffix(3) : recent.suffix(2)).compactMap(\.burn)
        guard !burns.isEmpty else { return nil }
        let rate = burns.reduce(0,+)/Double(burns.count)
        guard rate >= 0.05 else { return nil }
        let left = lapsLeft(r)
        return Estimate(left:left,tank:line.tank,rate:rate,margin:line.tank/rate-Double(left),laps:burns.count,proven:!recent.isEmpty)
    }

    // Spare laps by the game's own figure. An implausibly large one may count the whole tank.
    private func dash(_ r: Race) -> Double? {
        let left = Double(lapsLeft(r))
        if absolute { return lines.last.flatMap { $0.lap == Int(r.lap) ? $0.dash-left : nil } }
        let value = Double(r.fuel)
        return value < max(1.5,left*0.6) ? value : nil
    }

    // How a driver hears it. A quarter of a lap is as fine as the estimate gets.
    static func amount(_ laps: Double) -> String {
        switch abs(laps) {
        case ..<0.375: return "a quarter of a lap"
        case ..<0.625: return "half a lap"
        case ..<0.875: return "three quarters of a lap"
        case ..<1.25: return "one lap"
        case ..<1.75: return "one and a half laps"
        default: return "\(Int(min(abs(laps),99).rounded())) laps"
        }
    }

    private func detail(_ e: Estimate, _ r: Race) -> String {
        let over = "over \(e.left) lap\(e.left == 1 ? "" : "s")"
        var text = String(format:"Burning %.2f kilos a lap. ",e.rate)
        text += e.margin < 0 ? String(format:"Target %.2f %@.",e.tank/Double(e.left),over)
                             : String(format:"We can use %.2f %@.",e.tank/Double(e.left),over)
        if e.margin < 0, let dash = dash(r), dash > 0 { text += " The game's figure assumes a lower burn." }
        return text
    }

    // The answer to "How's my fuel?"
    func advice(_ state: Race, at time: Double) -> Advice? {
        var r = state
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0, fresh(&r,7,time) != 0 else { return nil }
        guard let e = estimate(r) else {
            if let last = lines.last, last.lap == Int(r.lap), let burn = last.burn, burn < 0.05 {
                return Advice(.monitor,"Fuel isn't burning in this session.","The tank did not drop over the last full lap.")
            }
            guard let dash = dash(r) else { return nil }
            let why = "This is the game's figure. Our own needs one full green lap after lap one."
            if dash <= -0.125 { return Advice(.fuel,"Fuel is \(Self.amount(dash)) short. Lift and coast.",why) }
            return Advice(.monitor,dash < 0.125 ? "Fuel is just enough." : "Fuel is good. About \(Self.amount(dash)) spare.",why)
        }
        if e.short { return Advice(.fuel,"Fuel is \(Self.amount(e.margin)) short. Lift and coast.",detail(e,r)) }
        if let pace, e.tank/pace-Double(e.left) < 0.1 {
            return Advice(.monitor,"Fuel is on target. Keep lifting.",detail(e,r))
        }
        if e.margin < 0.125 { return Advice(.monitor,"Fuel is tight. Lift where it's free.",detail(e,r)) }
        return Advice(.monitor,"Fuel is good. About \(Self.amount(e.margin)) spare.",detail(e,r))
    }

    // Whether the fuel readout deserves a warning color.
    func low(_ state: Race, at time: Double) -> Bool { advice(state,at:time)?.move == .fuel }

    // At most one unprompted call a lap, and only when the driver should change something.
    mutating func next(_ state: Race, at time: Double, clear: Bool, quiet: Bool) -> Advice? {
        var r = state
        guard clear, fresh(&r,1,time) != 0, fresh(&r,2,time) != 0, fresh(&r,7,time) != 0,
              r.race != 0, r.active != 0, r.paused == 0, r.red == 0, r.caution == 0, r.pit == 0,
              let e = estimate(r), spokenLap < Int(r.lap) else { return nil }
        let after = e.left-1
        // One measured lap is enough only if the game agrees, three if it doesn't.
        let doubt = dash(r).map { $0 >= 0 } ?? false
        let sure = e.laps >= (doubt ? 3 : 2) || (e.laps == 1 && dash(r).map { $0 < 0 } == true)

        if e.short {
            guard saving ? e.proven : sure, !saving || Int(r.lap)-spokenLap >= (after < Self.reminder ? 1 : Self.reminder) else { return nil }
            let again = saving
            if pace == nil { pace = e.rate }
            // Called well into a lap, most of that lap was already driven.
            since = Int(r.lap)+(time-(lines.last?.at ?? time) < 15 ? 1 : 2)
            settled = false
            cleared = false
            spokenLap = Int(r.lap)
            return Advice(.fuel,again ? "Still \(Self.amount(e.margin)) short on fuel. Lift earlier."
                                      : "Fuel is \(Self.amount(e.margin)) short. Lift and coast.",detail(e,r))
        }
        if let old = pace {
            guard e.proven, e.margin >= 0 else { return nil }
            if e.tank/old-Double(e.left) >= 0.1 {
                pace = nil
                cleared = true
                if quiet { return nil }
                spokenLap = Int(r.lap)
                return Advice(.monitor,"Fuel is good now. No more lifting.",detail(e,r))
            }
            guard !settled, !quiet else { return nil }
            settled = true
            spokenLap = Int(r.lap)
            return Advice(.monitor,"Fuel is on target. Keep lifting.",detail(e,r))
        }
        guard !cleared, !quiet, sure, r.total >= 10, (1...Self.closing).contains(after), e.margin >= 0.5 else { return nil }
        cleared = true
        spokenLap = Int(r.lap)
        return Advice(.monitor,"Fuel is good to the end. No need to lift.",detail(e,r))
    }
}
