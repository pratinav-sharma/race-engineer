import Foundation

// Measures the full cost of a green-flag stop from every car's lap times:
// in-lap plus out-lap, less two of that car's normal laps. This includes braking
// for the lane, the stop and the launch, wherever the timing line sits in the pits.
struct PitLossMeter {
    private struct Entry {
        var lap: Int32 = 0, stops: Int32 = 0
        var sawStart = false, dirty = false, pitted = false
        var clean = [Int]()
        var inLap: Int?
    }
    private var session: UInt64 = 0
    private var last = 0.0
    private var entries = [Entry](repeating:Entry(),count:Int(MAX_CARS))
    private var samples = [Int]()

    // The middle value ignores a stop with wing repairs or a served penalty.
    var loss: Int? { Self.median(samples) }
    private static func median(_ values: [Int]) -> Int? {
        values.isEmpty ? nil : values.sorted()[values.count/2]
    }

    // Call once per lap packet. Returns true when a new stop was measured.
    @discardableResult mutating func observe(_ state: Race, at time: Double) -> Bool {
        var r = state
        if session != r.uid { self = PitLossMeter(); session = r.uid }
        guard r.race != 0, fresh(&r,1,time) != 0 else { return false }
        if time < last || time-last >= 1 { entries = [Entry](repeating:Entry(),count:Int(MAX_CARS)) }
        last = time
        let disturbed = r.caution != 0 || r.red != 0 || r.rain != 0 || r.paused != 0
        var measured = false
        for slot in entries.indices {
            let car = carAt(&r,Int32(slot))
            var e = entries[slot]
            defer { entries[slot] = e }
            guard car.active != 0, car.lap > 0 else { e = Entry(); continue }
            if car.lap == e.lap+1 && e.lap > 0 {
                let time = Int(car.lastMS)
                let usable = e.sawStart && !e.dirty && (20_000...600_000).contains(time)
                if let first = e.inLap {
                    if usable, car.stops == e.stops+1, e.clean.count >= 2, let normal = Self.median(e.clean) {
                        let loss = first + time - 2*normal
                        if (10_000...60_000).contains(loss) { samples.append(loss); measured = true }
                    }
                    e.inLap = nil
                    e.clean = [] // The next set runs at a different pace.
                    e.stops = car.stops
                } else if e.pitted {
                    e.inLap = usable ? time : nil
                    if !usable { e.clean = []; e.stops = car.stops }
                } else if usable && e.lap > 1 {
                    e.stops = car.stops
                    e.clean.append(time)
                    if e.clean.count > 3 { e.clean.removeFirst() }
                }
                e.lap = car.lap
                e.sawStart = true
                e.dirty = false
                e.pitted = false
            } else if car.lap != e.lap {
                e = Entry()
                e.lap = car.lap
                e.stops = car.stops
            }
            e.dirty = e.dirty || disturbed
            e.pitted = e.pitted || car.pit != 0
        }
        return measured
    }
}

// Decides the stop before the safety car appears, then re-checks it live.
struct SafetyCarPlan {
    // Starting estimates. Both need calibrating against recorded races.
    static let typicalLoss = 22_000
    static let cautionShare = 0.6 // Cost of a stop under caution relative to green.
    static let nearWindow = 3, freshWear = 30, wornOut = 65
    static let youngSet = 5 // Laps. Changing newer tires early wastes a stop.

    private struct Green {
        let session: UInt64
        let driver, lap, stops: Int32
        let planned: Int?
        let lastLap: Int? // Final lap the current set should complete.
        let fitted, compound: Int32 // The lap this set went on, and what it is.
    }
    private var green: Green?
    private var used = [Int32:Set<Int32>]() // Compounds run, by the stops made before them.
    private var watching: (session: UInt64, driver: Int32)?
    private var unseen = false // Joined after a stop, so earlier tires are unknown.
    var pitEntry: Float? // Metres into the lap, once a car has been seen turning in.

    static func dry(_ compound: Int32) -> Bool { (16...18).contains(compound) }
    static func wet(_ compound: Int32) -> Bool { compound == 7 || compound == 8 }
    static func name(_ compound: Int32) -> String {
        compound == 16 ? "softs" : compound == 17 ? "mediums" : "hards"
    }
    static func target(_ r: Race) -> Int? {
        r.blocked == 0 && r.ideal >= r.lap && r.ideal < r.total ? Int(r.ideal) : nil
    }

    mutating func observe(_ state: Race, lapsLeft: Int?, at time: Double) {
        var r = state
        if let old = watching, old.session != r.uid || old.driver != r.player { self = SafetyCarPlan() }
        if watching == nil { watching = (r.uid,r.player); unseen = r.stops > 0 }
        // A flashback undoes later stints but not the ones already run.
        if let old = green {
            // A red flag allows new tires without a stop being counted. Nothing is owed after that.
            let changed = r.pit == 0 && fresh(&r,7,time) != 0 && (r.compound != old.compound || r.lap-r.age > old.fitted+1)
            if r.stops < old.stops || changed { green = nil }
            else if r.lap < old.lap {
                green = Green(session:old.session,driver:old.driver,lap:r.lap,stops:old.stops,planned:old.planned,
                              lastLap:nil,fitted:old.fitted,compound:old.compound)
            }
        }
        used = used.filter { $0.key <= r.stops }
        // In the lane the stop count and the compound can disagree.
        if r.pit == 0, fresh(&r,7,time) != 0, Self.dry(r.compound) || Self.wet(r.compound) { used[r.stops,default:[]].insert(r.compound) }
        guard r.caution == 0, r.pit == 0, r.rain == 0, r.red == 0 else { return }
        // Early in a lap the wear forecast can drop out. Keep the last one for this set.
        let kept = green?.stops == r.stops ? green?.lastLap : nil
        green = Green(session:r.uid,driver:r.player,lap:r.lap,stops:r.stops,planned:owed(r),
                      lastLap:lapsLeft.map { Int(r.lap)+$0-1 } ?? kept,
                      fitted:max(green?.fitted ?? Int32.min,r.lap-r.age),compound:r.compound)
    }

    // Dry races normally need two compounds.
    func needsChange(_ r: Race) -> Bool { !unseen && compounds(r).count == 1 }
    private func compounds(_ r: Race) -> Set<Int32> {
        var all = used.values.reduce(into:Set<Int32>()) { $0.formUnion($1) }
        if Self.dry(r.compound) { all.insert(r.compound) }
        // Running intermediates or wets lifts the two-compound rule for the whole race.
        return all.contains(where:Self.wet) || Self.wet(r.compound) ? [] : all
    }

    // The planned stop, including one whose lap has gone by without it. The game
    // drops its target then, but the stop is still to come.
    func owed(_ r: Race) -> Int? {
        if r.ownPlan != 0, r.ownStops == 0 { return nil } // Our plan has dropped it.
        if let next = Self.target(r) { return next }
        guard let green, green.session == r.uid, green.driver == r.player, green.stops == r.stops,
              let missed = green.planned, r.lap < r.total, r.lap > missed || r.blocked != 0 else { return nil }
        return missed
    }

    // Fastest available dry set rated to the finish. Failing that, the longest lasting.
    func nextSet(_ state: Race, laps: Int, at time: Double) -> (known: Bool, compound: Int32?, covers: Bool) {
        var r = state
        // The game cycles this packet through all cars, so allow a longer gap.
        guard r.seen.12 > 0, time-r.seen.12 < 15 else { return (false,nil,false) }
        let all: [TyreSet] = (0..<Int32(TYRE_SETS)).map { tyreSetAt(&r,$0) }
        var sets = all.filter { $0.available != 0 && $0.fitted == 0 && Self.dry($0.compound) && $0.life > 0 }
        // Change compound if only one has been used.
        let compounds = compounds(r)
        let agreed = r.ownPlan != 0 ? sets.filter { $0.compound == r.ownCompound }.max(by: { $0.life < $1.life }) : nil
        if needsChange(r) {
            let other = sets.filter { !compounds.contains($0.compound) }
            if !other.isEmpty { sets = other }
        }
        // Name the race plan's tires, so every call agrees on the next set.
        // Close to its lap, the plan has already checked the set against our own wear.
        let near = r.ownStops > 0 && Int(r.ideal)-Int(r.lap) <= Self.nearWindow
        if let agreed, agreed.life >= laps || near { return (true,agreed.compound,agreed.life >= laps) }
        if let best = sets.filter({ $0.life >= laps }).min(by: { $0.compound < $1.compound }) {
            return (true,best.compound,true)
        }
        return (true,(agreed ?? sets.max(by: { $0.life < $1.life }))?.compound,false)
    }

    // The next lap whose pit entry can still be made after hearing the call.
    func boxLap(_ r: Race) -> Int {
        guard r.trackLength > 0 else { return Int(r.lap) }
        let last = pitEntry.map { $0-150 } ?? Float(r.trackLength)-400
        return Int(r.lap) + (r.lapDistance > last ? 1 : 0)
    }
    static func when(_ lap: Int, _ r: Race) -> String { lap > Int(r.lap) ? "next lap" : "this lap" }

    // Position after a stop if every other car stays out. Nil when a gap is missing.
    static func rejoin(_ state: Race, loss: Int) -> (position: Int, margin: Int)? {
        var r = state
        guard r.trackLength > 0, (1...Int32(MAX_CARS)).contains(r.pos) else { return nil }
        let cars = (0..<Int32(MAX_CARS)).map { carAt(&r,$0) }.filter { $0.active != 0 }
        let me = carAt(&r,r.player)
        let behind = cars.filter { $0.position > r.pos }.sorted { $0.position < $1.position }
        var total = 0, position = Int(r.pos), expected = r.pos+1
        for car in behind {
            guard car.position == expected else { return nil }
            expected += 1
            if me.distance-car.distance >= Float(r.trackLength) { break } // A lap down.
            guard car.gap > 0 else { return nil }
            total += Int(car.gap)
            if total >= loss { return (position,total-loss) }
            if car.pit == 0 { position += 1 }
        }
        return (position,Int.max)
    }

    // Under green this answers "what if", and under caution "what now".
    func advice(_ state: Race, at time: Double) -> Advice? {
        var r = state
        let live = r.caution == 1 || r.caution == 2
        guard live || r.caution == 0, fresh(&r,1,time) != 0, fresh(&r,2,time) != 0,
              r.race != 0, r.active != 0, r.paused == 0, r.red == 0, r.rain == 0, r.pit == 0,
              r.lap > 0, r.lap <= r.total, fresh(&r,7,time) != 0, Self.dry(r.compound) else { return nil }

        let known = green.flatMap { $0.session == r.uid && $0.driver == r.player && $0.stops == r.stops ? $0 : nil }
        // A planned lap that passes under caution is still a stop we owe.
        let planned = live && known != nil ? known?.planned : owed(r)
        let after = Int(r.total-r.lap) // Laps left once this one ends.
        let wear = fresh(&r,10,time) != 0 ? Int(r.wear) : nil
        let choice = nextSet(r,laps:after,at:time)
        let greenLoss = r.pitLossMS > 0 ? Int(r.pitLossMS) : Self.typicalLoss
        let exit = Self.rejoin(r,loss:Int(Double(greenLoss)*Self.cautionShare))

        func stay(_ why: String) -> Advice {
            Advice(.stayOut,live ? "Stay out." : "Stay out if there's a safety car.",why)
        }
        func box(_ why: String) -> Advice {
            let tires = choice.compound.map { " for " + Self.name($0) } ?? ""
            let traffic = exit.map { "Rejoin near P\($0.position) if nobody else stops." } ?? "Rejoin position unknown."
            return Advice(.box,live ? "Box \(Self.when(boxLap(r),r))\(tires)." : "Box\(tires) if there's a safety car.",why+" "+traffic)
        }

        guard after >= 1 else { return stay("Final lap.") }
        let overdue = planned.map { $0 <= Int(r.lap) && boxLap(r) == Int(r.lap) } ?? false
        if live && r.returning != 0 && !overdue { return stay("Racing is about to resume. A stop now costs close to full time.") }
        if choice.known && choice.compound == nil { return stay("No spare dry tires available.") }
        let worn = (wear ?? 0) >= Self.wornOut

        guard boxLap(r) < Int(r.total) else { return stay("Too late to stop before the final lap.") }
        guard after >= 3 || (planned != nil && needsChange(r)) else { return stay("Too few laps left to use new tires.") }

        if let planned {
            let near = planned-Int(r.lap) <= Self.nearWindow
            if !near, !worn, r.age < Int32(Self.youngSet) {
                return stay("Too early. These tires are nearly new and the planned stop is lap \(planned).")
            }
            if choice.covers { return box("Takes the lap \(planned) stop at a lower cost. New tires are rated to the finish.") }
            if worn || near {
                return box("The planned stop is lap \(planned), so take it at a lower cost.")
            }
            return stay("Too early. The planned stop is lap \(planned) and no spare set is confirmed to reach the finish.")
        }
        // One lap short is within the error of the forecast, and caution laps are gentle.
        if !r.staysOut && (worn || known?.lastLap.map({ $0 < Int(r.total)-1 }) == true) {
            return box("These tires are not expected to reach the finish.")
        }
        // A bonus stop must cost nothing. The virtual version ends too soon to rely on.
        if r.caution != 2, choice.covers, let wear, wear >= Self.freshWear, let exit,
           exit.position == Int(r.pos), exit.margin >= 2000 {
            return box("Free stop on current gaps, with new tires for the restart.")
        }
        return stay("No stop is planned and track position is worth more.")
    }
}

// The first call goes out with the safety car alert. After that, speak only if the
// decision holds a new answer for three seconds, and at most twice per caution.
struct CautionRadio {
    private var spoken: Advice.Move?
    private var wet = false // The box call was for inters or wets.
    private var stops: Int32 = 0
    private var changes = 0
    private var pending: (move: Advice.Move, wet: Bool, since: Double)?

    mutating func announced(_ move: Advice.Move, wet: Bool = false, stops: Int32) {
        self = CautionRadio()
        spoken = move
        self.wet = wet
        self.stops = stops
    }

    // Racing resumes before the stop was made, so take the box call back.
    mutating func withdraw(stops: Int32) -> Bool {
        guard spoken == .box, stops == self.stops else { return false }
        spoken = .stayOut
        pending = nil
        return true
    }

    mutating func changed(_ move: Advice.Move, wet: Bool = false, stops: Int32, at time: Double, clear: Bool) -> Bool {
        // Nothing to correct before the first call or once the stop is done.
        guard let spoken, stops == self.stops, move != spoken || (move == .box && wet != self.wet), changes < 2 else { pending = nil; return false }
        guard let waiting = pending, waiting.move == move, waiting.wet == wet, time >= waiting.since else {
            pending = (move,wet,time)
            return false
        }
        guard clear, time-waiting.since >= 3 else { return false }
        self.spoken = move
        self.wet = wet
        pending = nil
        changes += 1
        return true
    }
}
