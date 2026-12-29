import Foundation

@main struct RivalTests {
    // P6 on lap 10 of 20, a stop due on lap 12, rivals 1.5s ahead and 2s behind.
    static func race(_ time: Double) -> Race {
        var r = Race()
        r.uid = 5; r.race = 1; r.active = 1; r.player = 0; r.pos = 6; r.lap = 10; r.total = 20
        r.gap = 1500; r.ideal = 12; r.latest = 14; r.wear = 40; r.compound = 17; r.age = 9
        r.trackLength = 5000; r.lapDistance = 1000
        r.seen.1 = time; r.seen.2 = time; r.seen.7 = time; r.seen.10 = time; r.seen.12 = time
        withUnsafeMutableBytes(of:&r.field) { raw in
            let cars = raw.bindMemory(to:Car.self)
            cars[0] = Car(position:6,lap:10,pit:0,stops:0,active:1,gap:1500,lastMS:0,compound:17,age:9,penalties:0,distance:0)
            cars[1] = Car(position:5,lap:10,pit:0,stops:0,active:1,gap:900,lastMS:0,compound:17,age:18,penalties:0,distance:0)
            cars[2] = Car(position:7,lap:10,pit:0,stops:1,active:1,gap:2000,lastMS:0,compound:18,age:1,penalties:0,distance:0)
        }
        withUnsafeMutableBytes(of:&r.sets) { raw in
            raw.bindMemory(to:TyreSet.self)[0] = TyreSet(compound:18,available:1,fitted:0,life:20)
        }
        return r
    }
    static func car(_ r: inout Race, _ slot: Int, _ change: (inout Car) -> Void) {
        withUnsafeMutableBytes(of:&r.field) { change(&$0.bindMemory(to:Car.self)[slot]) }
    }

    // Run two seconds, send the chosen cars into the lane at one second, then listen.
    static func calls(_ pitting: [Int], quiet: Bool = false, clearAfter: Double = 0,
                      _ change: (inout Race, Double) -> Void = { _,_ in }) -> [Advice] {
        var watch = RivalWatch(), heard = [Advice]()
        for tick in 0...150 {
            let into = Double(tick)/10, time = 100+into
            var r = race(time)
            for slot in pitting where into >= 1 { car(&r,slot) { $0.pit = 1 } }
            change(&r,into)
            watch.observe(r,packet:2,event:Int32(ACCEPT),at:time)
            let plan = SafetyCarPlan()
            if let call = watch.next(r,plan:plan,at:time,clear:into >= clearAfter,quiet:quiet) {
                heard.append(call)
                let order = call.move == .box
                precondition(watch.recent(at:time+14) == (order ? nil : call) && watch.recent(at:time+15) == nil)
                precondition((watch.standing(r) != nil) == order)
            }
        }
        return heard
    }
    static func expect(_ heard: [Advice], _ calls: [String], line: UInt = #line) {
        precondition(heard.map(\.call) == calls,"line \(line): \(heard)")
    }

    // The lane starts 550 metres before the line on lap 10.
    static func entry() {
        for (distance,lap,ideal,expected) in [(Float(4532),10,12,"next lap"),(80,11,12,"this lap"),(4200,10,12,"this lap")] {
            var watch = RivalWatch(), plan = SafetyCarPlan(), heard = [String]()
            for tick in 0...20 {
                var r = race(100+Double(tick)/10)
                r.lap = Int32(lap); r.ideal = Int32(ideal); r.lapDistance = distance
                car(&r,2) { $0.distance = 9*5000+4450; $0.pit = tick > 10 ? 1 : 0 }
                watch.observe(r,packet:2,event:Int32(ACCEPT),at:100+Double(tick)/10)
                plan.pitEntry = watch.pitEntry
                if let call = watch.next(r,plan:plan,at:100+Double(tick)/10,clear:true,quiet:false) { heard.append(call.call) }
            }
            precondition(watch.pitEntry == 4450)
            precondition(heard == ["Car behind has pitted. Box \(expected) for hards."],"\(distance): \(heard)")
        }
    }

    // The order outlives a lap and a position change, then ends with the stop or its lap.
    static func order() {
        var watch = RivalWatch(), r = race(100)
        r.lapDistance = 4800
        for _ in 0..<2 { watch.observe(r,packet:2,event:Int32(ACCEPT),at:100) }
        car(&r,2) { $0.pit = 1 }
        watch.observe(r,packet:2,event:Int32(ACCEPT),at:100.1)
        _ = watch.next(r,plan:SafetyCarPlan(),at:100.1,clear:true,quiet:false)
        precondition(watch.standing(r)?.call == "Box next lap for hards.")
        r.lap = 11; r.pos = 5; r.lapDistance = 10
        precondition(watch.standing(r)?.call == "Box this lap for hards.")
        var s = RaceSituation(session:5,driver:0,lap:11,position:5,total:20,goal:.automatic)
        s.rivalStop = watch.standing(r)
        precondition(s.choices(for:.stop)[0].move == .box && s.choices(for:.rivalStop)[0].move == .box)
        var done = r; done.stops = 1
        precondition(watch.standing(done) == nil)
        done = r; done.lap = 12
        precondition(watch.standing(done) == nil)
        // The planned lap went by without the stop, so it still needs covering.
        var plan = SafetyCarPlan(), late = race(100)
        plan.observe(late,lapsLeft:nil,at:100)
        late.lap = 13; late.age = 12
        plan.observe(late,lapsLeft:nil,at:100)
        precondition(plan.owed(late) == 12)
        s.caution = true
        s.rivals = Advice(.monitor,"Ahead, hards.","")
        precondition(s.choices(for:.rivals)[0].call == "Ahead, hards.")
    }

    // With a lap call playing, a box order goes ahead and anything else waits.
    static func priority() {
        for (slot,ideal,talking,free) in [(2,12,"Car behind has pitted. Box this lap for hards.",nil),
                                          (2,0,nil,"Car behind has pitted. Stay out."),
                                          (1,12,nil,"Car ahead has pitted. Push now.")] as [(Int,Int32,String?,String?)] {
            var watch = RivalWatch(), r = race(100)
            r.ideal = ideal
            for _ in 0..<2 { watch.observe(r,packet:2,event:Int32(ACCEPT),at:100) }
            car(&r,slot) { $0.pit = 1 }
            watch.observe(r,packet:2,event:Int32(ACCEPT),at:100.1)
            let plan = SafetyCarPlan()
            precondition(watch.next(r,plan:plan,at:100.1,clear:false,order:true,quiet:false)?.call == talking)
            precondition(watch.next(r,plan:plan,at:100.2,clear:true,quiet:false)?.call == free)
        }
    }

    static func main() {
        priority()
        let cover = "Car behind has pitted. Box this lap for hards."
        expect(calls([]),[])
        expect(calls([2]),[cover])
        expect(calls([1]),["Car ahead has pitted. Push now."])
        expect(calls([1,2]),[cover]) // One order at a time.
        expect(calls([1,2],quiet:true),[cover])
        expect(calls([2]) { r,_ in r.lapDistance = 4800 },["Car behind has pitted. Box next lap for hards."])

        // Distance, plan and tire limits.
        expect(calls([2]) { r,_ in car(&r,2) { $0.gap = 3001 } },["Car behind has pitted. No need to cover yet."])
        expect(calls([2]) { r,_ in car(&r,2) { $0.gap = 10_001 } },[])
        expect(calls([2]) { r,_ in r.ideal = 0 },["Car behind has pitted. Stay out."])
        expect(calls([2]) { r,_ in r.ideal = 16 },["Car behind has pitted. Stay out."])
        let short: (inout Race, Double) -> Void = { r,_ in
            r.ideal = 13
            withUnsafeMutableBytes(of:&r.sets) { $0.bindMemory(to:TyreSet.self)[0].life = 5 }
        }
        expect(calls([2],short),["Car behind has pitted. Stay out."])
        expect(calls([2]) { r,t in short(&r,t); r.ideal = 12 },[cover])
        expect(calls([1]) { r,_ in r.ideal = 0 },["Car ahead has pitted."])
        expect(calls([1]) { r,_ in r.wear = 65 },["Car ahead has pitted. Box this lap for hards."])

        // Our own stop is due now, or would fall on the last lap.
        expect(calls([1]) { r,_ in r.ideal = 10 },["Car ahead has pitted. Box this lap for hards."])
        expect(calls([2]) { r,_ in r.lap = 19; r.ideal = 19; r.lapDistance = 4800 },["Car behind has pitted. Stay out."])
        entry()
        order()

        // Silence when it is not a racing stop.
        expect(calls([2]) { r,_ in car(&r,2) { $0.penalties = 1 } },[])
        for key in [\Race.caution, \.rain, \.red, \.paused, \.pit] {
            expect(calls([2]) { r,_ in r[keyPath:key] = 1 },[])
        }
        expect(calls([2]) { r,_ in r.lap = 20 },[])
        expect(calls([2]) { r,_ in r.lap = 1 },[])
        // Already in the lane when we first see them, or a gap in the data.
        expect(calls([2]) { r,_ in car(&r,2) { $0.pit = 1 } },[])
        // Speak late if the radio is busy, but not after ten seconds.
        expect(calls([2],clearAfter:10),[cover])
        expect(calls([2],clearAfter:11.5),[])

        var r = race(100)
        let tires = RivalWatch.tires(r,at:100)!
        precondition(tires.call == "Ahead, mediums, 18 laps old. Behind, hards, 1 lap old.")
        precondition(tires.reason == "Ahead 9 laps older than ours, 0 stops. Behind 8 laps fresher than ours, 1 stop.")
        precondition(RivalWatch.tires(r,at:104) == nil)
        car(&r,1) { $0.active = 0 }
        precondition(RivalWatch.tires(r,at:100)!.call.hasPrefix("Behind"))

        // The strategy demo through the real decoder.
        var live = Race(), watch = RivalWatch(), plan = SafetyCarPlan(), heard = [String]()
        var bytes = [UInt8](repeating:0,count:1460)
        for tick in 0..<580 {
            let time = 1+Double(tick)/10
            for id: Int32 in [1,6,7,10,12,2] {
                let n = strategyPacket(Int32(tick),id,&bytes,1460)
                let event = feed(&live,&bytes,n,time)
                watch.observe(live,packet:Int(id),event:event,at:time)
            }
            plan.observe(live,lapsLeft:nil,at:time)
            if let call = watch.next(live,plan:plan,at:time,clear:true,quiet:false) { heard.append("\(tick) "+call.call) }
        }
        precondition(heard == ["80 Car behind has pitted. Box this lap for softs."],"\(heard)")
        print("Rival checks passed — cover, push, limits, penalties, cautions, timing, tires and demo.")
    }
}
