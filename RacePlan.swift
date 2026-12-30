import Foundation

// Compares every way to reach the finish on the tires the player has left: no more
// stops, one or two. It uses the player's own wear, the pace of each set as the game
// reports it, and the measured pit loss. Traffic is not simulated.
struct RacePlan {
    static let wearLimit = 70.0     // End of a stint. Puncture risk climbs from here.
    static let stretchedLimit = 85.0 // Only when no plan stays under the first limit.
    static let keepMargin = 5.0     // Extra wear allowed to a plan already given, so it does not flicker.
    static let extraStopGain = 3000.0 // A further stop must win this much, because it risks traffic.
    static let switchGain = 2000.0  // Leave a plan already given alone unless another is this much faster.
    static let fuelGain = 50.0      // Typical lap time gained per lap as fuel burns off, in ms.

    struct Stop: Equatable { let lap: Int; let compound: Int32 }
    struct Option: Equatable {
        let stops: [Stop]
        let cost: Double // Milliseconds to the finish, comparable only between options.
    }
    struct Choice: Equatable {
        let best: Option
        let other: Option? // The best plan with a different number of stops.
        let latest: Int    // Last lap the first stop can wait for at little cost.
        let made, lap, total, fitted: Int
        let compound: Int32
        let measuredLaps, loss: Int
        let assumedLoss, stretched: Bool
        let gameLap: Int?
    }

    private struct Line { let lap, stops, compound: Int32; let wear: [Double] }
    private struct Key: Equatable {
        let lap, stops, compound, fitted, loss: Int32
        let change: Bool
    }

    private(set) var choice: Choice?
    private var session: UInt64 = 0
    private var driver: Int32 = -1
    private var lap: Int32 = 0
    private var dirty = true, crossed = false, wet = false, gameStops = false
    private var line: Line?
    private var pitted = 0.0
    private var rates = [Int32:[Double]]() // Worst wheel, points per clean lap.
    private var usable = [Int32:Int]()
    private var pace = [Int32:Double](), paceWear = Double.infinity
    private var stints = [[(loss: Double, time: Double)]]()
    private var key: Key?

    private static func dry(_ compound: Int32) -> Bool { (16...18).contains(compound) }
    private static func wear(_ r: Race) -> [Double] {
        let w = r.wearExact
        return [Double(w.0),Double(w.1),Double(w.2),Double(w.3)]
    }
    // Lap time lost at a given wear, in ms: about 0.6s at 30%, 1.4s at 50% and 2.3s at 70%.
    static func fade(_ wear: Double) -> Double { 12*wear+0.3*wear*wear }

    mutating func observe(_ state: Race, packet: Int, needsChange: Bool, from first: Int, at time: Double) {
        var r = state
        if session != r.uid || driver != r.player {
            self = RacePlan()
            session = r.uid
            driver = r.player
        }
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0 else { return }
        guard r.race != 0, r.active != 0, modernF1(&r) != 0, r.lap > 0, r.lap < r.total else { choice = nil; key = nil; return }

        if r.lap != lap {
            // Only a lap watched from line to line can be measured.
            let next = r.lap == lap+1
            if !next || dirty { line = nil }
            crossed = next && lap > 0
            lap = r.lap
            dirty = false
        }
        if r.pit != 0 { pitted = time; line = nil; key = nil }
        if r.pit != 0 || r.caution != 0 || r.rain != 0 || r.red != 0 || r.paused != 0 { dirty = true }
        if r.pit == 0, fresh(&r,7,time) != 0, r.compound == 7 || r.compound == 8 { wet = true }
        if r.stops == 0, r.gameIdeal > 0 { gameStops = true }
        if packet == 10 { measure(r,at:time) }
        if packet == 12 { readSets(r,at:time) }

        if r.rain != 0 || r.red != 0 { choice = nil; key = nil; return }
        if let choice, Int(r.stops) != choice.made, r.pit == 0 { key = nil }
        // Hold the plan through cautions. The safety car call decides then.
        guard r.pit == 0, r.caution == 0, r.paused == 0, !crossed, Self.dry(r.compound),
              fresh(&r,7,time) != 0, fresh(&r,10,time) != 0, setsReady(r,at:time) else { return }
        // Races need two dry compounds, except sprints and very short ones. The game
        // planning a stop settles it.
        let ruled = gameStops || r.sprint == 0 && (r.trackLength == 0 || Int(r.trackLength)*Int(r.total) >= 60_000)
        let now = Key(lap:r.lap,stops:r.stops,compound:r.compound,fitted:r.lap-r.age,loss:r.pitLossMS,
                      change:needsChange && ruled && !wet)
        guard key != now else { return }
        key = now
        choice = decide(r,change:now.change,from:max(first,Int(r.lap)))
    }

    private func setsReady(_ state: Race, at time: Double) -> Bool {
        var r = state
        // After a stop, wait until the list shows the new set.
        guard r.seen.12 > pitted, time-r.seen.12 < 15 else { return false }
        return (0..<Int32(TYRE_SETS)).contains { i in
            let set = tyreSetAt(&r,i)
            return set.fitted != 0 && set.compound == r.compound
        }
    }

    private mutating func measure(_ r: Race, at time: Double) {
        guard r.pit == 0, Self.dry(r.compound) else { return }
        let current = Self.wear(r)
        // The opening lap counts when it was seen from the grid.
        if line == nil, r.lap == 1, r.age == 0, r.lapDistance < 300, !dirty {
            line = Line(lap:1,stops:r.stops,compound:r.compound,wear:current)
        }
        guard crossed else { return }
        crossed = false
        let old = line
        line = Line(lap:r.lap,stops:r.stops,compound:r.compound,wear:current)
        guard let old, old.lap == r.lap-1, old.stops == r.stops, old.compound == r.compound else {
            stints.append([])
            return
        }
        let used = zip(current,old.wear).map { $0-$1 }
        guard used.allSatisfy({ $0 >= 0 }), let most = used.max(), (0.1...40).contains(most) else { return }
        rates[r.compound,default:[]].append(most)
        if rates[r.compound]!.count > 6 { rates[r.compound]!.removeFirst() }
        if old.lap > 1, (20_000...600_000).contains(r.lastMS) {
            if stints.isEmpty { stints.append([]) }
            let middle = (current.max()!+old.wear.max()!)/2
            stints[stints.count-1].append((Self.fade(middle),Double(r.lastMS)+Self.fuelGain*Double(old.lap)))
        }
    }

    private mutating func readSets(_ state: Race, at time: Double) {
        var r = state
        guard r.pit == 0, r.seen.12 > pitted, fresh(&r,10,time) != 0 else { return }
        let sets = (0..<Int32(TYRE_SETS)).map { (set:tyreSetAt(&r,$0),pace:setPaceAt(&r,$0)) }.filter { Self.dry($0.set.compound) }
        for item in sets where item.pace.usable > 0 {
            usable[item.set.compound] = max(usable[item.set.compound] ?? 0,Int(item.pace.usable))
        }
        // The game gives each set's pace against the fitted one. Read it while that is
        // freshest, so its wear hardly matters, and add back what wear there is.
        let worn = Self.wear(r).max()!
        guard worn < paceWear, sets.contains(where: { $0.set.fitted != 0 && $0.set.compound == r.compound }) else { return }
        var table = [r.compound:0.0]
        for item in sets where item.set.fitted == 0 && item.set.compound != r.compound {
            let delta = Double(item.pace.deltaMS)+Self.fade(worn)-Self.fade(Double(item.pace.wear))
            table[item.set.compound] = min(table[item.set.compound] ?? .infinity,delta)
        }
        // A softer set that is slower means the reading is not what we expect.
        let known = table.sorted { $0.key < $1.key }.map(\.value)
        guard table.count > 1, sets.contains(where: { $0.pace.deltaMS != 0 }), table.values.allSatisfy({ abs($0) < 5000 }),
              zip(known,known.dropFirst()).allSatisfy({ $0 <= $1 }) else { return }
        pace = table
        paceWear = worn
    }

    private func pace(of compound: Int32, against fitted: Int32) -> Double {
        if let value = pace[compound] { return value }
        // Typical steps, joined on to whatever has been read.
        let usual: (Int32) -> Double = { Double($0-17)*600 }
        let anchor = pace[fitted] != nil ? fitted : pace.keys.min() ?? fitted
        return (pace[anchor] ?? usual(anchor))+usual(compound)-usual(anchor)
    }

    private func rate(of compound: Int32, fitted: Int32) -> Double? {
        func measured(_ c: Int32) -> Double? {
            guard let list = rates[c], list.count >= 2 else { return nil }
            return list.reduce(0,+)/Double(list.count)
        }
        if let own = measured(compound) { return own }
        // Scale from a set we have driven, by the laps the game rates each compound for.
        guard let source = ([fitted]+rates.keys.sorted()).first(where: { measured($0) != nil }), let base = measured(source) else { return nil }
        if let a = usable[source], let b = usable[compound] { return base*Double(a)/Double(b) }
        let usual: [Int32:Double] = [16:1.4,17:1,18:0.75]
        return base*usual[compound]!/usual[source]!
    }

    // How strongly wear costs this driver time. Starts at typical and moves only as laps prove it.
    private var strength: Double {
        let noise = 500.0*500, doubt = 0.4*0.4
        var xx = 0.0, xy = 0.0
        for stint in stints where stint.count >= 3 {
            let middle = stint.map(\.time).sorted()[stint.count/2]
            let laps = stint.filter { abs($0.time-middle) < 3000 }
            guard laps.count >= 3 else { continue }
            let x = laps.map(\.loss).reduce(0,+)/Double(laps.count), y = laps.map(\.time).reduce(0,+)/Double(laps.count)
            for lap in laps { xx += (lap.loss-x)*(lap.loss-x); xy += (lap.loss-x)*(lap.time-y) }
        }
        return min(max((xy/noise+1/doubt)/(xx/noise+1/doubt),0.5),2)
    }

    private struct Tire {
        let compound: Int32
        let start, rate: Double
        var costs = [0.0] // Total after each lap.
        init(compound: Int32, start: Double, rate: Double, pace: Double, strength: Double, laps: Int, limit: Double) {
            self.compound = compound
            self.start = start
            self.rate = rate
            for i in 0..<laps where start+rate*Double(i+1) <= limit {
                costs.append(costs[i]+pace+strength*RacePlan.fade(start+rate*(Double(i)+0.5)))
            }
        }
        func cost(_ laps: Int, within limit: Double) -> Double? {
            costs.indices.contains(laps) && (laps == 0 || start+rate*Double(laps) <= limit) ? costs[laps] : nil
        }
    }

    private func decide(_ state: Race, change: Bool, from first: Int) -> Choice? {
        var r = state
        guard let rate = rate(of:r.compound,fitted:r.compound) else { return nil }
        let total = Int(r.total), lap = Int(r.lap)
        let assumed = r.pitLossMS <= 0
        let loss = assumed ? SafetyCarPlan.typicalLoss : Int(r.pitLossMS)
        let done = r.trackLength > 0 ? min(max(Double(r.lapDistance)/Double(r.trackLength),0),1) : 0
        let strength = strength
        let worn = Self.wear(r).max()!+rate*(1-done) // By the end of this lap.

        // The two freshest sets of each compound are all a plan can need.
        var spare = [Int32:[Double]]()
        for i in 0..<Int32(TYRE_SETS) {
            let set = tyreSetAt(&r,i)
            guard set.available != 0, set.fitted == 0, Self.dry(set.compound), set.life > 0 else { continue }
            spare[set.compound,default:[]].append(Double(setPaceAt(&r,i).wear))
        }
        spare = spare.mapValues { Array($0.sorted().prefix(2)) }

        for limit in [Self.wearLimit,Self.stretchedLimit] {
            // Build to the looser limit, and hold new plans to the real one.
            let current = Tire(compound:r.compound,start:worn,rate:rate,pace:pace(of:r.compound,against:r.compound),
                               strength:strength,laps:total-lap,limit:limit+Self.keepMargin)
            var tires = [Int32:[Tire]]()
            for (compound,list) in spare {
                guard let rate = self.rate(of:compound,fitted:r.compound) else { continue }
                tires[compound] = list.map {
                    Tire(compound:compound,start:$0,rate:rate,pace:pace(of:compound,against:r.compound),
                         strength:strength,laps:total-lap,limit:limit+Self.keepMargin)
                }
            }
            // Nil when a tire would not last, a set is missing or a compound is still owed.
            func cost(_ stops: [Stop], kept: Bool = false) -> Double? {
                let limit = kept ? limit+Self.keepMargin : limit
                if change, !stops.contains(where: { $0.compound != r.compound }) { return nil }
                var sum = Double(loss*stops.count), from = lap, tire = current, used = [Int32:Int]()
                for stop in stops {
                    guard stop.lap >= first, stop.lap < total, stop.lap > from || (from == lap && stop.lap == lap),
                          let stint = tire.cost(stop.lap-from,within:limit), let list = tires[stop.compound] else { return nil }
                    let index = used[stop.compound,default:0]
                    guard index < list.count else { return nil }
                    used[stop.compound] = index+1
                    sum += stint
                    from = stop.lap
                    tire = list[index]
                }
                guard let last = tire.cost(total-from,within:limit) else { return nil }
                return sum+last
            }

            var found = [Option?](repeating:nil,count:3)
            func consider(_ stops: [Stop]) {
                guard let cost = cost(stops) else { return }
                if cost < found[stops.count]?.cost ?? .infinity { found[stops.count] = Option(stops:stops,cost:cost) }
            }
            consider([])
            if first < total {
                for a in tires.keys.sorted() {
                    for one in first..<total {
                        consider([Stop(lap:one,compound:a)])
                        for b in tires.keys.sorted() {
                            for two in one+1..<max(total,one+1) { consider([Stop(lap:one,compound:a),Stop(lap:two,compound:b)]) }
                        }
                    }
                }
            }
            let options = found.compactMap { $0 }
            func score(_ o: Option) -> Double { o.cost+Self.extraStopGain*Double(o.stops.count) }
            let fresh = options.min { score($0) < score($1) }
            let kept = choice.flatMap { old -> Option? in
                let stops = Array(old.best.stops.dropFirst(max(Int(r.stops)-old.made,0)))
                return cost(stops,kept:true).map { Option(stops:stops,cost:$0) }
            }
            guard var best = kept ?? fresh else { continue }
            if let fresh, score(best) > score(fresh)+Self.switchGain { best = fresh }
            var latest = best.stops.first?.lap ?? 0
            while latest > 0, let slower = cost([Stop(lap:latest+1,compound:best.stops[0].compound)]+best.stops.dropFirst(),kept:true),
                  slower <= best.cost+Self.switchGain { latest += 1 }
            let other = options.filter { $0.stops.count != best.stops.count }.min { $0.cost < $1.cost }
            let game = r.gameIdeal >= r.lap && r.gameIdeal < r.total && (r.ownPlan != 0 ? r.gameBlocked : r.blocked) == 0 ? Int(r.gameIdeal) : nil
            return Choice(best:best,other:other,latest:latest,made:Int(r.stops),lap:lap,total:total,
                          fitted:max(lap-Int(r.age)-1,0),compound:r.compound,
                          measuredLaps:rates.values.map(\.count).reduce(0,+),loss:loss,
                          assumedLoss:assumed,stretched:limit > Self.wearLimit,gameLap:game)
        }
        return nil
    }

    // A plan made before the latest stop is out of date.
    func current(_ r: Race) -> Choice? { choice.flatMap { session == r.uid && Int(r.stops) == $0.made ? $0 : nil } }

    // Everything that follows the pit window now follows this plan.
    func apply(to r: inout Race) {
        guard r.pit == 0 else { return }
        guard let choice = current(r) else {
            if r.ownPlan != 0 { setRacePlan(&r,-1,0,0,0) }
            return
        }
        let next = choice.best.stops.first
        setRacePlan(&r,Int32(choice.best.stops.count),Int32(next?.lap ?? 0),Int32(choice.latest),next?.compound ?? 0)
        r.ownWorn = choice.stretched ? 1 : 0
    }
}

extension RacePlan.Choice {
    private static func number(_ n: Int) -> String { n == 0 ? "no stop" : n == 1 ? "one stop" : n == 2 ? "two stops" : "\(n) stops" }
    private static func upper(_ s: String) -> String { s.prefix(1).uppercased()+s.dropFirst() }
    // What the driver would call it, counting stops already made.
    func title(_ option: RacePlan.Option) -> String { Self.upper(Self.number(made+option.stops.count)) }
    // Positive when the other plan is slower.
    var margin: Double? { other.map { ($0.cost-best.cost)/1000 } }

    func advice(at lap: Int) -> Advice {
        func when(_ stop: RacePlan.Stop) -> String {
            stop.lap <= lap ? "this lap" : stop.lap == lap+1 ? "next lap" : "on lap \(stop.lap)"
        }
        let stops = best.stops, call: String
        if stops.isEmpty {
            call = (made == 0 ? "No stop needed." : "No more stops.")+" These tires reach the finish."
        } else {
            let count = made == 0 ? Self.upper(Self.number(stops.count))+"." : stops.count == 1 ? "One more stop." : "Two more stops."
            let list = stops.map { "\(SafetyCarPlan.name($0.compound)) \(when($0))" }.joined(separator:", ")
            call = "\(count) \(Self.upper(list))."
        }
        var why = [String]()
        if let other, let margin {
            let name = Self.number(made+other.stops.count), seconds = Int(abs(margin).rounded())
            let amount = seconds == 1 ? "a second" : "\(seconds) seconds"
            if seconds == 0 { why.append("\(Self.upper(name)) would be about level.") }
            else if margin > 0 { why.append("About \(amount) quicker than \(name).") }
            else if other.stops.count > stops.count { why.append("\(Self.upper(name)) could be \(amount) quicker, but not enough to risk traffic.") }
            else { why.append("\(Self.upper(name)) could be \(amount) quicker, but not enough to change the plan.") }
        } else {
            why.append("No other plan works on the tires left.")
        }
        if stretched { why.append("Tires will be heavily worn by the end of a stint.") }
        if assumedLoss { why.append("Assumes a stop costs \(loss/1000) seconds.") }
        if let gameLap, let first = stops.first, abs(first.lap-gameLap) > 1 { why.append("The game suggests lap \(gameLap).") }
        return Advice(.plan,call,why.joined(separator:" "))
    }

    // Stints from the current set to the flag, for drawing.
    func stints(_ option: RacePlan.Option) -> [(compound: Int32, from: Int, to: Int)] {
        let ends = option.stops.map(\.lap)+[total]
        let starts = [fitted]+option.stops.map(\.lap), kinds = [compound]+option.stops.map(\.compound)
        return ends.indices.map { (kinds[$0],starts[$0],ends[$0]) }
    }
}

// Says the plan once when it is ready, then only when it really changes.
struct PlanRadio {
    private var session: UInt64 = 0
    private var told: (stops: [RacePlan.Stop], made: Int, lap: Int)?
    private var doubt: Int? // The lap a different plan first appeared.

    mutating func next(_ choice: RacePlan.Choice?, race r: Race, clear: Bool, quiet: Bool) -> Advice? {
        if session != r.uid { self = PlanRadio(); session = r.uid }
        guard let choice, clear, !quiet, r.pit == 0, Int(r.stops) == choice.made else { return nil }
        let plan = choice.best.stops, advice = choice.advice(at:Int(r.lap))
        guard let old = told else {
            told = (plan,choice.made,choice.lap)
            return advice
        }
        // A flashback to before the last call starts from what was said then.
        let expected = Array(old.stops.dropFirst(max(choice.made-old.made,0)))
        let same = expected.map(\.compound) == plan.map(\.compound) &&
            zip(expected,plan).allSatisfy { abs($0.lap-$1.lap) < 3 }
        if same { doubt = nil; return nil }
        // One odd lap can move the plan. Wait to see it again, unless a stop is close.
        let since = doubt ?? choice.lap
        doubt = since
        let soon = [expected.first,plan.first].contains { $0.map { $0.lap <= Int(r.lap)+2 } ?? false }
        guard soon || abs(choice.lap-since) >= 2 else { return nil }
        doubt = nil
        told = (plan,choice.made,choice.lap)
        return Advice(.plan,"New plan. "+advice.call,advice.reason)
    }
}
