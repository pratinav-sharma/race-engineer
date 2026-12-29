import Foundation

// Follows the cars directly ahead and behind. Reports a stop as they enter the
// pit lane, while there is still time to answer it on the next lap.
struct RivalWatch {
    static let coverGap = 3_000   // An undercut from further back is unlikely to work.
    static let interest = 10_000  // Ignore stops by cars outside our race.
    static let coverWindow = 5    // Bring our own stop forward by this many laps at most.
    static let lifetime = 10.0    // A late call is worse than none.

    private struct Neighbor { let slot, gap: Int32 }
    private struct Stop { let ahead: Bool; let gap: Int; let seen: Double }
    private struct Box { let lap: Int; let stops: Int32; let tires, reason: String }

    private var ahead: Neighbor?, behind: Neighbor?
    private var waiting = [Stop]()
    private var spoken: (call: Advice, at: Double)?
    private var box: Box?
    private(set) var pitEntry: Float?
    private var last = 0.0
    private var session: UInt64 = 0

    private static func racing(_ state: Race, _ time: Double) -> Bool {
        var r = state
        return fresh(&r,1,time) != 0 && fresh(&r,2,time) != 0 && r.race != 0 && r.active != 0 &&
            r.paused == 0 && r.caution == 0 && r.red == 0 && r.rain == 0 && r.pit == 0 &&
            r.lap > 1 && r.lap < r.total
    }

    mutating func observe(_ state: Race, packet: Int, event: Int32, at time: Double) {
        var r = state
        guard event != CANCEL_CALL, session == r.uid, Self.racing(r,time) else {
            self = RivalWatch()
            session = r.uid
            return
        }
        guard packet == 2 else { return }
        if time < last || time-last >= 1 { ahead = nil; behind = nil }
        last = time
        // A drive-through or stop-go is not a tire stop.
        for (neighbor,front) in [(behind,false),(ahead,true)] {
            guard let neighbor else { continue }
            let car = carAt(&r,neighbor.slot)
            if car.active != 0, car.pit != 0, car.penalties == 0, neighbor.gap <= Self.interest {
                waiting.append(Stop(ahead:front,gap:Int(neighbor.gap),seen:time))
                let into = car.distance-Float(car.lap-1)*Float(r.trackLength)
                if into > Float(r.trackLength)/2, into < Float(r.trackLength) { pitEntry = into }
            }
        }
        func neighbor(_ position: Int32) -> Neighbor? {
            let slots = (0..<Int32(MAX_CARS)).filter {
                let car = carAt(&r,$0)
                return car.active != 0 && car.position == position
            }
            guard slots.count == 1, let slot = slots.first, carAt(&r,slot).pit == 0 else { return nil }
            let gap = position < r.pos ? r.gap : carAt(&r,slot).gap
            return gap > 0 ? Neighbor(slot:slot,gap:gap) : nil
        }
        ahead = r.pos > 1 ? neighbor(r.pos-1) : nil
        behind = neighbor(r.pos+1)
    }

    // A box call stands until the stop is made or its lap has gone.
    func standing(_ r: Race) -> Advice? {
        guard let box, session == r.uid, box.stops == r.stops, r.pit == 0, Int(r.lap) <= box.lap else { return nil }
        return Advice(.box,"Box \(SafetyCarPlan.when(box.lap,r))\(box.tires).",box.reason)
    }

    // Any other call is kept briefly so "Why?" can explain it.
    func recent(at time: Double) -> Advice? {
        spoken.flatMap { time-$0.at < 15 && $0.call.move != .box ? $0.call : nil }
    }

    // Judge a stop when the radio is free, using the race as it is then.
    mutating func next(_ r: Race, plan: SafetyCarPlan, at time: Double, clear: Bool, order urgent: Bool? = nil, quiet: Bool) -> Advice? {
        waiting.removeAll { time-$0.seen >= Self.lifetime }
        // One order at a time. Another stop nearby does not change it.
        if standing(r) != nil { waiting = [] }
        guard clear || urgent == true, Self.racing(r,time) else { return nil }
        // A threat from behind comes first.
        waiting = waiting.filter { !$0.ahead } + waiting.filter(\.ahead)
        var i = 0
        while i < waiting.count {
            let (call,order) = Self.judge(waiting[i].ahead,gap:waiting[i].gap,race:r,plan:plan,at:time)
            // Only a box order may talk over a routine lap call.
            if call.move != .box && !quiet && !clear { i += 1; continue }
            waiting.remove(at:i)
            if quiet && call.move != .box { continue }
            box = order
            spoken = (call,time)
            return call
        }
        return nil
    }

    private static func judge(_ ahead: Bool, gap: Int, race r: Race, plan: SafetyCarPlan, at time: Double) -> (Advice,Box?) {
        let who = ahead ? "Car ahead has pitted." : "Car behind has pitted."
        let distance = String(format:"%.1fs",Double(gap)/1000)
        let after = Int(r.total-r.lap)
        let planned = plan.owed(r)
        let lap = plan.boxLap(r)
        let spare = plan.nextSet(r,laps:after,at:time)
        let tires = spare.compound.map { " for " + SafetyCarPlan.name($0) } ?? ""
        let due = planned.map { $0-Int(r.lap) <= coverWindow } ?? false
        // Stopping early only works if the new set lasts, or the stop was imminent anyway.
        let ready = due && lap < Int(r.total) && (after >= 3 || plan.needsChange(r)) && !(spare.known && spare.compound == nil) &&
            (spare.covers || planned.map { $0-Int(r.lap) <= 2 } ?? false)

        func order(_ why: String) -> (Advice,Box?) {
            (Advice(.box,"\(who) Box \(SafetyCarPlan.when(lap,r))\(tires).",why),
             Box(lap:lap,stops:r.stops,tires:tires,reason:why))
        }

        if ahead {
            guard let planned, due else {
                return (Advice(.monitor,who,"They were \(distance) ahead. Our stop is not due, so hold our own pace."),nil)
            }
            if r.wear >= Int32(SafetyCarPlan.wornOut), ready { return order("Our tires are too worn to gain by staying out.") }
            if planned <= Int(r.lap), ready { return order("Our stop is due now.") }
            return (Advice(.attack,"\(who) Push now.","They were \(distance) ahead. Clear road until our stop on lap \(planned) is the chance to jump them."),nil)
        }
        if gap > coverGap {
            return (Advice(.monitor,"\(who) No need to cover yet.","They were \(distance) back, likely too far for new tires to jump us in one lap."),nil)
        }
        if ready, let planned {
            let due = planned < Int(r.lap) ? "already due" : "due by lap \(planned)"
            return order("Covers the undercut. They were \(distance) back and our stop is \(due).")
        }
        let why = planned.map { due ? "It is too late to answer, or no spare set suits the laps left." : "Our stop on lap \($0) is too far off to bring forward." }
            ?? "We have no stop planned, so they need to pass us on track."
        return (Advice(.stayOut,"\(who) Stay out.","They were \(distance) back. \(why)"),nil)
    }

    // Tire age and compound stay visible even when online rivals restrict telemetry.
    static func tires(_ state: Race, at time: Double) -> Advice? {
        var r = state
        guard fresh(&r,2,time) != 0, fresh(&r,7,time) != 0 else { return nil }
        let names: [Int32:String] = [16:"softs",17:"mediums",18:"hards",7:"intermediates",8:"wets"]
        let cars = (0..<Int32(MAX_CARS)).map { carAt(&r,$0) }.filter { $0.active != 0 }
        func describe(_ position: Int32, _ side: String) -> (call: String, detail: String)? {
            let found = cars.filter { $0.position == position }
            guard found.count == 1, let car = found.first, let name = names[car.compound] else { return nil }
            let gap = r.age-car.age
            let compare = gap == 0 ? "same age as ours" : "\(abs(gap)) lap\(abs(gap) == 1 ? "" : "s") \(gap > 0 ? "fresher" : "older") than ours"
            return ("\(side), \(name), \(car.age) lap\(car.age == 1 ? "" : "s") old.",
                    "\(side) \(compare), \(car.stops) stop\(car.stops == 1 ? "" : "s").")
        }
        let found = [r.pos > 1 ? describe(r.pos-1,"Ahead") : nil,describe(r.pos+1,"Behind")].compactMap { $0 }
        guard !found.isEmpty else { return nil }
        return Advice(.monitor,found.map(\.call).joined(separator:" "),found.map(\.detail).joined(separator:" "))
    }
}
