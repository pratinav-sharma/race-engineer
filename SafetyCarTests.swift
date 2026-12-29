import Foundation

@main struct SafetyCarTests {
    static let track: Float = 5000

    // P6 on lap 10 of 20 with cars 1, 4, 9 and 30 seconds behind.
    static func race() -> Race {
        var r = Race()
        r.uid = 9; r.race = 1; r.active = 1; r.player = 5; r.pos = 6; r.lap = 10; r.total = 20
        r.compound = 17; r.age = 9; r.wear = 40; r.ideal = 12; r.latest = 14
        r.trackLength = Int32(track); r.lapDistance = 1000
        set(&r,5,Car(position:6,lap:10,pit:0,stops:0,active:1,gap:1500,lastMS:90_000,compound:17,age:9,penalties:0,distance:46_000))
        for (i,gap) in [1000,3000,5000,21_000].enumerated() {
            set(&r,6+i,Car(position:Int32(7+i),lap:10,pit:0,stops:0,active:1,gap:Int32(gap),
                           lastMS:90_000,compound:17,age:9,penalties:0,distance:45_900-Float(i)*200))
        }
        sets(&r,[(17,12,true),(18,20,false),(16,6,false)])
        stamp(&r,100)
        return r
    }
    static func set(_ r: inout Race, _ slot: Int, _ car: Car) {
        withUnsafeMutableBytes(of:&r.field) { $0.bindMemory(to:Car.self)[slot] = car }
    }
    static func edit(_ r: inout Race, _ slot: Int, _ change: (inout Car) -> Void) {
        withUnsafeMutableBytes(of:&r.field) { change(&$0.bindMemory(to:Car.self)[slot]) }
    }
    static func sets(_ r: inout Race, _ list: [(Int32,Int32,Bool)]) {
        withUnsafeMutableBytes(of:&r.sets) { raw in
            let all = raw.bindMemory(to:TyreSet.self)
            for i in all.indices {
                all[i] = i < list.count ? TyreSet(compound:list[i].0,available:1,fitted:list[i].2 ? 1 : 0,life:list[i].1) : TyreSet()
            }
        }
    }
    static func stamp(_ r: inout Race, _ time: Double) {
        r.seen.1 = time; r.seen.2 = time; r.seen.7 = time; r.seen.10 = time; r.seen.12 = time
    }
    // Prepare under green, then deploy the safety car with any later changes.
    static func call(_ caution: Int32 = 1, lapsLeft: Int? = nil, green: (inout Race) -> Void = { _ in },
                     later: (inout Race) -> Void = { _ in }) -> Advice? {
        var r = race(), plan = SafetyCarPlan()
        green(&r)
        plan.observe(r,lapsLeft:lapsLeft,at:100)
        r.caution = caution
        later(&r)
        return plan.advice(r,at:100.5)
    }

    static func decisions() {
        var plan = SafetyCarPlan()
        plan.observe(race(),lapsLeft:nil,at:100)
        precondition(plan.advice(race(),at:100)?.call == "Box for hards if there's a safety car.")

        // A 22s stop at 60% is 13.2s, which drops us behind three cars.
        let due = call()!
        precondition(due.call == "Box this lap for hards." && due.move == .box && due.reason.contains("P9"))
        precondition(call(2)!.move == .box)
        precondition(call(later:{ $0.lapDistance = 4700 })!.call == "Box next lap for hards.")
        // The game may clear or move its plan once the safety car is out.
        precondition(call(later:{ $0.ideal = 0 })!.move == .box)
        precondition(call(later:{ $0.lap = 13 })!.move == .box)
        // Already stopped, so nothing is owed.
        precondition(call(later:{ $0.stops = 1; $0.blocked = 12; $0.wear = 2 })!.move == .stayOut)
        precondition(call(later:{ $0.returning = 1 })!.reason.contains("resume"))

        // Far from the window with no set rated to the finish.
        let short: (inout Race) -> Void = { $0.ideal = 16; sets(&$0,[(17,12,true),(18,8,false)]) }
        precondition(call(green:short)!.reason.contains("Too early"))
        precondition(call(green:{ short(&$0); $0.wear = 70 })!.move == .box)
        precondition(call(green:{ short(&$0); $0.ideal = 13 })!.call == "Box this lap for hards.")
        precondition(call(green:{ $0.seen.12 = 0 })!.call == "Box this lap.")
        precondition(call(green:{ sets(&$0,[(17,12,true)]) })!.reason.contains("No spare"))

        // No stop planned.
        let none: (inout Race) -> Void = { $0.ideal = 0 }
        precondition(call(green:none)!.move == .stayOut)
        precondition(call(lapsLeft:9,green:none)!.reason.contains("expected"))
        precondition(call(lapsLeft:10,green:none)!.move == .stayOut) // One lap short is marginal.
        let alone: (inout Race) -> Void = { r in none(&r); edit(&r,6) { $0.gap = 16_000 } }
        precondition(call(green:alone)!.reason.contains("Free stop"))
        precondition(call(2,green:alone)!.move == .stayOut)
        precondition(call(green:{ alone(&$0); $0.wear = 29 })!.move == .stayOut)
        precondition(call(green:{ alone(&$0); edit(&$0,6) { $0.gap = 15_000 } })!.move == .stayOut)
        precondition(call(green:{ none(&$0); $0.wear = 70; $0.lap = 18 })!.reason.contains("Too few"))
        precondition(call(later:{ $0.lap = 20 })!.reason == "Final lap.")

        // The planned lap passed under green without the stop, which is still owed.
        for ideal: Int32 in [12,0] {
            var late = race()
            plan = SafetyCarPlan()
            plan.observe(late,lapsLeft:nil,at:99)
            late.lap = 13; late.age = 12; late.ideal = ideal
            plan.observe(late,lapsLeft:nil,at:100)
            late.lap = 14; late.age = 13
            plan.observe(late,lapsLeft:nil,at:100)
            late.caution = 1
            precondition(plan.advice(late,at:100)!.call == "Box this lap for softs.")
            late.returning = 1
            precondition(plan.advice(late,at:100)!.move == .box)
            late.stops = 1
            precondition(plan.owed(late) == nil)
        }
        // The game dropped a target that was still ahead, so nothing is owed.
        var dropped = race()
        plan = SafetyCarPlan()
        plan.observe(dropped,lapsLeft:nil,at:99)
        dropped.ideal = 0
        plan.observe(dropped,lapsLeft:nil,at:100)
        precondition(plan.owed(dropped) == nil)

        // A flashback keeps the missed stop. New tires under a red flag settle it.
        for red in [false,true] {
            var r = race()
            plan = SafetyCarPlan()
            plan.observe(r,lapsLeft:nil,at:99)
            r.lap = 14; r.age = 13
            plan.observe(r,lapsLeft:nil,at:100)
            r.lap = 13
            if red { r.age = 1 } else { plan.observe(r,lapsLeft:nil,at:100); r.age = 12 }
            plan.observe(r,lapsLeft:nil,at:100)
            precondition(plan.owed(r) == (red ? nil : 12))
        }

        // Near the finish, only the compound rule is worth a stop.
        for (stops,move) in [(Int32(0),Advice.Move.box),(1,.stayOut)] {
            var r = race()
            plan = SafetyCarPlan()
            if stops == 1 { r.compound = 18; plan.observe(r,lapsLeft:nil,at:100); r.compound = 17; r.stops = 1 }
            r.lap = 18; r.age = 17; r.ideal = 18
            plan.observe(r,lapsLeft:nil,at:100)
            r.caution = 1
            precondition(plan.advice(r,at:100)!.move == move)
            r.lap = 19; r.lapDistance = 4800
            precondition(plan.advice(r,at:100)!.move == .stayOut)
        }

        // New tires are not changed early, unless the next stop is close.
        precondition(call(green:{ $0.age = 1; $0.ideal = 18 })!.reason.contains("nearly new"))
        precondition(call(green:{ $0.age = 1 })!.move == .box)

        // A known pit entry decides which lap can still be made.
        var near = race()
        plan = SafetyCarPlan()
        plan.pitEntry = 4300
        near.lapDistance = 4200; near.caution = 1
        precondition(plan.advice(near,at:100)!.call.hasPrefix("Box next lap"))

        // A flashback to before the stop forgets the set fitted there.
        var back = race()
        plan = SafetyCarPlan()
        plan.observe(back,lapsLeft:nil,at:99)
        sets(&back,[(17,12,false),(18,20,false)])
        back.pit = 1; back.stops = 1; back.compound = 18
        plan.observe(back,lapsLeft:nil,at:99)
        back.pit = 0
        plan.observe(back,lapsLeft:nil,at:99)
        back.stops = 0; back.compound = 17
        plan.observe(back,lapsLeft:nil,at:100)
        back.caution = 1
        precondition(plan.advice(back,at:100)!.call == "Box this lap for hards.")

        // Two compounds: once both have run, the fastest set that lasts wins.
        var r = race()
        plan = SafetyCarPlan()
        r.lap = 5; r.compound = 18
        plan.observe(r,lapsLeft:nil,at:99)
        r = race(); r.lap = 14; r.ideal = 15
        plan.observe(r,lapsLeft:nil,at:100)
        r.caution = 1
        precondition(plan.advice(r,at:100)!.call == "Box this lap for softs.")

        for key in [\Race.rain, \.red, \.pit, \.paused] {
            precondition(call(later:{ $0[keyPath:key] = 1 }) == nil)
        }
        precondition(call(3) == nil && call(later:{ $0.compound = 7 }) == nil)
        precondition(call(later:{ $0.seen.2 = 90 }) == nil)
    }

    static func positions() {
        let r = race()
        precondition(SafetyCarPlan.rejoin(r,loss:900)! == (6,100))
        precondition(SafetyCarPlan.rejoin(r,loss:10_000)! == (9,20_000))
        precondition(SafetyCarPlan.rejoin(r,loss:40_000)! == (10,Int.max))
        var changed = r
        edit(&changed,7) { $0.gap = 0 }
        precondition(SafetyCarPlan.rejoin(changed,loss:10_000) == nil)
        edit(&changed,7) { $0.gap = 0; $0.distance = 40_000 } // Lapped cars cannot take the place.
        precondition(SafetyCarPlan.rejoin(changed,loss:10_000)!.position == 7)
        changed = r
        edit(&changed,6) { $0.pit = 1 }
        precondition(SafetyCarPlan.rejoin(changed,loss:10_000)!.position == 8)
        edit(&changed,8) { $0.active = 0 }
        precondition(SafetyCarPlan.rejoin(changed,loss:10_000) == nil)
    }

    // Two cars run 90s laps. One stops on lap 4 and loses 21s across two laps.
    static func measure(_ disturb: (inout Race, Double) -> Void = { _,_ in }) -> Int? {
        var meter = PitLossMeter(), found = 0
        func laps(_ stopper: Bool) -> [Int] { (1...8).map { stopper && $0 == 4 ? 96_000 : stopper && $0 == 5 ? 105_000 : 90_000 } }
        for tick in 0..<1400 {
            let time = Double(tick)/2
            var r = Race()
            r.uid = 4; r.race = 1; r.active = 1; r.total = 10
            r.seen.1 = 1+time; r.seen.2 = 1+time
            for slot in 0..<2 {
                let times = laps(slot == 1)
                var lap = 1, start = 0.0
                while lap <= times.count, start+Double(times[lap-1])/1000 <= time { start += Double(times[lap-1])/1000; lap += 1 }
                let into = time-start
                // The lane spans the timing line.
                let inLane = slot == 1 && ((lap == 4 && into > 90) || (lap == 5 && into < 15))
                let stopped = slot == 1 && (lap > 5 || (lap == 5 && into > 5))
                set(&r,slot,Car(position:Int32(slot+1),lap:Int32(lap),pit:inLane ? 1 : 0,stops:stopped ? 1 : 0,active:1,
                                gap:0,lastMS:lap > 1 ? Int32(times[lap-2]) : 0,compound:17,age:1,penalties:0,distance:0))
            }
            disturb(&r,time)
            if meter.observe(r,at:1+time) { found += 1 }
        }
        precondition(found == (meter.loss == nil ? 0 : 1))
        return meter.loss
    }

    static func radio() {
        var radio = CautionRadio()
        precondition(!radio.changed(.box,stops:0,at:1,clear:true))
        radio.announced(.box,stops:0)
        for t in 0...20 { precondition(!radio.changed(.box,stops:0,at:Double(t),clear:true)) }
        precondition(!radio.changed(.stayOut,stops:1,at:21,clear:true)) // Stopped as asked.
        precondition(!radio.changed(.stayOut,stops:0,at:22,clear:true))
        precondition(!radio.changed(.box,stops:0,at:23,clear:true))
        precondition(!radio.changed(.stayOut,stops:0,at:24,clear:true))
        precondition(!radio.changed(.stayOut,stops:0,at:27,clear:false))
        precondition(radio.changed(.stayOut,stops:0,at:28,clear:true))
        precondition(!radio.changed(.stayOut,stops:0,at:40,clear:true))
        // Taken back once when racing resumes, unless the stop was made.
        radio.announced(.box,stops:0)
        precondition(!radio.withdraw(stops:1) && radio.withdraw(stops:0) && !radio.withdraw(stops:0))
    }

    // The 36-second demo through the real decoder.
    static func demo() {
        var r = Race(), plan = SafetyCarPlan(), alerts = AlertQueue(), bytes = [UInt8](repeating:0,count:1460)
        var heard = [String]()
        for tick in 0..<360 {
            let time = 1+Double(tick)/10
            for id: Int32 in [1,6,7,10,11,12,2,3] {
                let n = demoPacket(Int32(tick),id,&bytes,1460)
                if n == 0 { continue }
                let event = feed(&r,&bytes,n,time)
                precondition(event > 0)
                if nextAlert(&alerts,&r,event,time) == FULL_SC { heard.append(plan.advice(r,at:time)?.call ?? "none") }
            }
            plan.observe(r,lapsLeft:nil,at:time)
        }
        precondition(heard == ["Box this lap for hards."],"\(heard)")
    }

    static func main() {
        decisions()
        positions()
        precondition(measure() == 21_000)
        precondition(measure { r,time in r.caution = (300...310).contains(time) ? 1 : 0 } == nil)
        precondition(measure { r,time in r.rain = (400...401).contains(time) ? 1 : 0 } == nil)
        precondition(measure { r,time in edit(&r,1) { $0.stops = 0 } } == nil) // Drive-through.
        radio()
        demo()

        var s = RaceSituation(session:1,driver:0,lap:5,position:4,total:12,goal:.automatic)
        precondition(s.choices(for:.safetyCar)[0].call == "No safety car plan yet.")
        s.safetyCar = Advice(.box,"Box this lap for hards.","Test")
        s.caution = true
        for topic in [StrategyTopic.stop,.battle,.safetyCar] { precondition(s.choices(for:topic)[0].move == .box) }
        precondition(s.choices(for:.undercut)[0].call == "Wait for green.")
        s.inPit = true
        precondition(s.choices(for:.stop)[0].call.contains("In the pits"))
        print("Safety car checks passed — decisions, tire sets, rejoin, measured pit loss, radio and demo.")
    }
}
