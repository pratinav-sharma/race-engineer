import Foundation

// Keeps score of what the engineer said: whether the player did it, and which cars
// they were ahead of before and after. Any advice that says box, stay out, attack or
// defend is scored, so a new kind of call needs only one line where it is spoken.
//
// A stop drops the car down the order until the others stop too, so positions right
// after it mean nothing. Each rival is settled a lap after both cars have made the same
// number of stops, or at the flag. What the other choice would have done is unknown.
struct CallScore {
    static let greenLoss = 22_000 // Same starting estimate as the safety car plan.

    private struct Rival {
        let slot: Int32, stops: Int32
        let behind: Bool // On equal stops, when the call was made.
        var pitted: Double? // Laps into the race when they stopped, inside the decision window.
        var level: Double?  // Since when both cars have been on equal stops.
        var settled: (at: Double, behind: Bool)?
    }
    private struct Entry {
        var call: Debrief.Call
        let at: Double, stops: Int32
        var caution: Bool, target: Int // The lap to stop on, for a box call.
        var rivals: [Rival]
        var decided: (at: Double, boxed: Bool)?
        var used: Double? // First time the battery went to overtake.
        var closed: Double?
        var replaced: Double? // When a changed mind took over. Hidden, unless a flashback undoes that.
        var pit: Bool { call.pit }
    }

    private(set) var session: UInt64?
    private var player: Int32 = -1
    private var earlier = [Debrief.Call]() // From before the app was restarted.
    private var entries = [Entry]()
    // Each car when last seen out of the pit lane. Nil until then.
    private var free = [(stops: Int32, behind: Bool)?](repeating:nil,count:Int(MAX_CARS))
    private var last = 0.0, next = 0
    private var over = false

    var calls: [Debrief.Call] { earlier + entries.filter { $0.replaced == nil }.map(\.call) }

    // Laps completed, including the part of this one.
    private static func progress(_ r: Race) -> Double {
        let part = r.trackLength > 0 ? Double(r.lapDistance)/Double(r.trackLength) : 0
        return Double(r.lap-1) + (part.isFinite ? min(max(part,0),0.999) : 0)
    }

    // Milliseconds from the player back to another car. Negative means ahead.
    private static func gap(_ r: Race, to position: Int32, _ cars: [Car]) -> Int? {
        let low = min(r.pos,position), high = max(r.pos,position)
        guard low >= 1, high > low else { return nil }
        var total = 0
        for place in low+1...high {
            let found = cars.filter { $0.position == place && $0.active != 0 }
            guard found.count == 1, found[0].gap > 0 else { return nil }
            total += Int(found[0].gap)
        }
        return position > r.pos ? total : -total
    }

    // `pitEntry` is metres into the lap, when known.
    mutating func called(_ advice: Advice, about topic: String, race state: Race, pitEntry: Float? = nil, at time: Double) {
        var r = state
        guard !over, session == r.uid, player == r.player, r.pit == 0, r.red == 0, r.active != 0, r.race != 0,
              fresh(&r,1,time) != 0, fresh(&r,2,time) != 0, r.lap > 0,
              [.box,.stayOut,.attack,.defend].contains(advice.move),
              // A prepared answer is not an order yet.
              !advice.call.hasSuffix("if there's a safety car."),
              // Passing a car in the pit lane says nothing about the push.
              advice.move != .attack || topic != StrategyTopic.rivalStop.rawValue else { return }
        let pit = advice.move == .box || advice.move == .stayOut
        let now = Self.progress(r), target = Int(r.lap) + (advice.call.contains("next lap") ? 1 : 0)
        var carried = [Rival]()
        if pit {
            if let open = entries.firstIndex(where: { $0.pit && $0.decided == nil && $0.closed == nil && $0.replaced == nil }) {
                // Repeating a call renews it. It does not count twice.
                if entries[open].call.move == advice.move.rawValue {
                    entries[open].target = target
                    entries[open].caution = r.caution != 0
                    return
                }
                let old = entries[open], boxing = old.call.move == Advice.Move.box.rawValue
                let stopped = old.rivals.filter { $0.pitted != nil }
                let entry = pitEntry ?? Float(r.trackLength)-100
                let missed = Int(r.lap) > old.target || (Int(r.lap) == old.target && r.trackLength > 0 && r.lapDistance > entry)
                if boxing ? missed : !stopped.isEmpty {
                    // The pit entry went by, or staying out already set us apart. That call stands.
                    entries[open].decided = (now,false)
                    entries[open].call.followed = !boxing
                } else {
                    // A changed mind replaces it, along with the stops made since.
                    entries[open].replaced = now
                    carried = stopped
                }
            }
        } else if entries.contains(where: {
            $0.call.move == advice.move.rawValue && $0.closed == nil &&
            $0.rivals.first?.slot == (advice.move == .attack ? r.aheadCar : r.behindCar)-1
        }) { return }

        let cars = (0..<Int32(MAX_CARS)).map { carAt(&r,$0) }
        let loss = r.pitLossMS > 0 ? Int(r.pitLossMS) : Self.greenLoss
        var rivals = [Rival]()
        for slot in 0..<Int32(MAX_CARS) where slot != r.player {
            let car = cars[Int(slot)]
            guard car.active != 0, car.position > 0, car.position != r.pos else { continue }
            if !pit && (car.pit != 0 || slot != (advice.move == .attack ? r.aheadCar : r.behindCar)-1) { continue }
            guard let seen = free[Int(slot)] else { continue }
            let extra = Int(seen.stops-r.stops)
            if let old = carried.first(where: { $0.slot == slot }) { rivals.append(old); continue }
            // Passing a car that is slowing for the lane is not a place won.
            var behind = car.pit != 0 ? seen.behind : car.position > r.pos
            if pit && extra != 0 {
                // One car still owes a stop, so compare them as if it had paid.
                guard let gap = Self.gap(r,to:car.position,cars) else { continue }
                behind = gap > extra*loss
            }
            rivals.append(Rival(slot:slot,stops:seen.stops,behind:behind))
        }
        guard pit || !rivals.isEmpty else { return }
        let call = Debrief.Call(id:next,lap:Int(r.lap),about:topic,move:advice.move.rawValue,text:advice.call,at:now)
        next += 1
        entries.append(Entry(call:call,at:now,stops:r.stops,caution:r.caution != 0,target:target,rivals:rivals))
    }

    // Call with every packet. `saved` brings back this race's calls after a restart.
    mutating func observe(_ state: Race, packet: Int, at time: Double, saved: [Debrief.Call]? = nil) {
        guard packet == 2 else { return }
        var r = state
        guard fresh(&r,1,time) != 0, r.race != 0 else { return }
        if session != r.uid || player != r.player {
            guard r.active != 0 else { return }
            self = CallScore()
            session = r.uid
            player = r.player
            earlier = (saved ?? []).map { old in
                var call = old
                if call.state == .open { call.state = .void; call.why = "The app closed before this played out" }
                return call
            }
            next = (earlier.map(\.id).max() ?? -1)+1
        }
        guard !over else { return }
        let ended = (3...7).contains(r.resultStatus)
        guard ended || (r.active != 0 && r.lap > 0) else { return }
        let cars = (0..<Int32(MAX_CARS)).map { carAt(&r,$0) }
        for slot in cars.indices where cars[slot].pit == 0 { free[slot] = (cars[slot].stops,cars[slot].position > r.pos) }
        let now = Self.progress(r)
        // Without a last point, the app has restarted and a flashback may have been missed.
        if !ended && (now < last-0.02 || last == 0) { rewind(to:now) }
        last = now
        for i in entries.indices where entries[i].closed == nil && entries[i].replaced == nil {
            update(&entries[i],r,cars,now,ended:ended,battery:fresh(&r,7,time) != 0)
        }
        // A fight that a stop or a safety car interrupted has nothing to teach.
        entries.removeAll { !$0.pit && $0.call.state == .void }
        over = ended
    }

    // A flashback takes back everything after the point it returns to.
    private mutating func rewind(to now: Double) {
        entries.removeAll { $0.at > now }
        earlier.removeAll { $0.at.map { $0 > now } ?? false }
        // The working behind these is gone, so one that needs judging again can't be.
        for i in earlier.indices where earlier[i].state == .scored && earlier[i].done.map({ $0 > now }) == true {
            earlier[i].state = .void
            earlier[i].why = "A flashback undid the result"
            earlier[i].won = []
            earlier[i].lost = []
        }
        for i in entries.indices {
            if let at = entries[i].closed, at > now {
                entries[i].closed = nil
                entries[i].call.state = .open
                entries[i].call.why = nil
                entries[i].call.done = nil
                entries[i].call.won = []
                entries[i].call.lost = []
            }
            if let at = entries[i].replaced, at > now { entries[i].replaced = nil }
            if let used = entries[i].used, used > now { entries[i].used = nil }
            if let decided = entries[i].decided, decided.at > now {
                entries[i].decided = nil
                entries[i].call.followed = nil
            }
            for j in entries[i].rivals.indices {
                if let at = entries[i].rivals[j].pitted, at > now { entries[i].rivals[j].pitted = nil }
                if let at = entries[i].rivals[j].level, at > now { entries[i].rivals[j].level = nil }
                if let done = entries[i].rivals[j].settled, done.at > now { entries[i].rivals[j].settled = nil }
            }
        }
    }

    private func update(_ e: inout Entry, _ r: Race, _ cars: [Car], _ now: Double, ended: Bool, battery: Bool) {
        func void(_ why: String) { e.call.state = .void; e.call.why = why; e.call.done = now; e.closed = now }
        if r.red != 0 { return void("A red flag reset the race") }
        if ended && r.resultStatus != 3 { return void("Your race ended early") }

        guard e.pit else {
            let rival = cars[Int(e.rivals[0].slot)]
            if r.pit != 0 || rival.pit != 0 || r.stops != e.stops || rival.stops != e.rivals[0].stops ||
                r.caution != 0 || (!ended && rival.active == 0) { return void("Interrupted") }
            if e.call.move == Advice.Move.attack.rawValue, battery {
                if e.used == nil, r.mode == 3 || r.overtakeActive != 0 { e.used = now }
                e.call.followed = e.used != nil
            }
            guard ended || now >= e.at+1 else { return }
            e.rivals[0].settled = (now,rival.position > r.pos)
            return close(&e,e.rivals,now)
        }

        if e.decided == nil {
            for j in e.rivals.indices where e.rivals[j].pitted == nil {
                let car = cars[Int(e.rivals[j].slot)]
                if car.stops > e.rivals[j].stops { e.rivals[j].pitted = now }
            }
            // Staying out under caution lasts until green. Any other call has a lap to spare.
            let waiting = e.caution && e.call.move == Advice.Move.stayOut.rawValue
            if r.stops > e.stops && (r.pit == 0 || ended) {
                e.decided = (now,true)
            } else if ended || (r.pit == 0 && (waiting ? r.caution == 0 : Int(r.lap) > e.target+1)) {
                e.decided = (now,false)
            }
            if let decided = e.decided {
                e.call.followed = decided.boxed == (e.call.move == Advice.Move.box.rawValue)
                // A car in the lane now is stopping too, unless it is there to serve a penalty.
                for j in e.rivals.indices where e.rivals[j].pitted == nil {
                    let car = cars[Int(e.rivals[j].slot)]
                    if car.pit != 0 && car.penalties == 0 { e.rivals[j].pitted = now }
                }
            }
        }
        guard let decided = e.decided else { return }
        // Staying out only matters against the cars that did the opposite.
        let involved = e.rivals.indices.filter { decided.boxed || e.rivals[$0].pitted != nil }
        for j in involved where e.rivals[j].settled == nil {
            let car = cars[Int(e.rivals[j].slot)]
            if ended {
                // Cars that finished ahead have already stopped racing. One listed behind has retired.
                if car.active != 0 || (car.position > 0 && car.position < r.pos) {
                    e.rivals[j].settled = (now,car.position > r.pos)
                }
                continue
            }
            guard car.active != 0, car.pit == 0, r.pit == 0, car.stops == r.stops else { e.rivals[j].level = nil; continue }
            let since = e.rivals[j].level ?? now
            e.rivals[j].level = since
            if now >= since+1 { e.rivals[j].settled = (now,car.position > r.pos) }
        }
        let field = involved.map { e.rivals[$0] }
        // Anyone still out of step waits for the flag. A retirement is dropped there.
        if ended || field.allSatisfy({ $0.settled != nil }) { close(&e,field,now) }
    }

    private func close(_ e: inout Entry, _ rivals: [Rival], _ now: Double) {
        e.call.won = rivals.filter { $0.settled?.behind == true && !$0.behind }.map { Int($0.slot) }
        e.call.lost = rivals.filter { $0.settled?.behind == false && $0.behind }.map { Int($0.slot) }
        e.call.state = .scored
        e.call.done = now
        e.closed = now
    }
}

// What the Debrief says about them.
extension Debrief.Call {
    var pit: Bool { move == Advice.Move.box.rawValue || move == Advice.Move.stayOut.rawValue }
    var places: Int { won.count-lost.count }

    var title: String {
        switch about {
        case StrategyTopic.safetyCar.rawValue: return "Safety car"
        case StrategyTopic.rivalStop.rawValue: return "Rival stop"
        case "rain": return "Rain"
        default: return "Pit stop"
        }
    }

    // One short line: what the player did, then what it changed.
    func outcome(live: Bool) -> String {
        let boxed = (move == Advice.Move.box.rawValue) == followed
        let did = followed == nil ? "" : boxed ? "You boxed" : "You stayed out"
        let result: String
        switch state {
        case .open where !live: result = followed == nil ? "No result, because the race data stopped" : "no result, because the race data stopped"
        case .open: result = followed == nil ? "Waiting on your move" : "still playing out"
        case .void: result = (why ?? "Not scored") + ", so no score"
        case .scored:
            func count(_ n: Int) -> String { "\(n) place\(n == 1 ? "" : "s")" }
            if won.isEmpty && lost.isEmpty { result = "no places changed" }
            else if lost.isEmpty { result = "gained \(count(won.count))" }
            else if won.isEmpty { result = "lost \(count(lost.count))" }
            else { result = "gained \(won.count), lost \(lost.count)" }
        }
        guard !did.isEmpty else { return result + "." }
        return did + (state == .void ? ". " : ", ") + result + "."
    }
}

extension Debrief {
    // Places the followed calls were worth. Each rival counts once, however many calls involved them.
    var engineer: (places: Int, calls: Int)? {
        let counted = (calls ?? []).filter { $0.state == .scored && $0.followed == true }
        guard !counted.isEmpty else { return nil }
        var rivals = [Int:Int]()
        for call in counted {
            for slot in call.won { rivals[slot,default:0] += 1 }
            for slot in call.lost { rivals[slot,default:0] -= 1 }
        }
        return (rivals.values.reduce(0) { $0+min(max($1,-1),1) },counted.count)
    }

    var pitCalls: [Call] { (calls ?? []).filter(\.pit) }

    // Attack and defend calls come often, so each kind gets one line.
    var battleCalls: [(title: String, detail: String, places: Int)] {
        let done = (calls ?? []).filter { !$0.pit && $0.state == .scored }
        func times(_ n: Int) -> String { n == 1 ? "once" : n == 2 ? "twice" : "\(n) times" }
        var lines = [(title: String, detail: String, places: Int)]()
        let attacks = done.filter { $0.move == Advice.Move.attack.rawValue }
        if !attacks.isEmpty {
            let used = attacks.filter { $0.followed == true }, passes = used.reduce(0) { $0+$1.won.count }
            lines.append(("Attack, called \(times(attacks.count))",
                          used.isEmpty ? "You didn't use overtake." :
                          "You used overtake \(times(used.count)), and \(passes == 0 ? "no pass came" : "passed \(times(passes))").",passes))
        }
        let defends = done.filter { $0.move == Advice.Move.defend.rawValue }
        if !defends.isEmpty {
            let lost = defends.reduce(0) { $0+$1.lost.count }
            lines.append(("Defend, called \(times(defends.count))",
                          lost == 0 ? "You kept the car behind you." : "The car behind got past \(times(lost)).",-lost))
        }
        return lines
    }
}
