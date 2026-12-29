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
                precondition(watch.recent(at:time+14) == call && watch.recent(at:time+15) == nil)
            }
        }
        return heard
    }
    static func expect(_ heard: [Advice], _ calls: [String], line: UInt = #line) {
        precondition(heard.map(\.call) == calls,"line \(line): \(heard)")
    }

    static func main() {
        let cover = "Car behind has pitted. Box this lap for hards."
        expect(calls([]),[])
        expect(calls([2]),[cover])
        expect(calls([1]),["Car ahead has pitted. Push now."])
        expect(calls([1,2]),[cover,"Car ahead has pitted. Push now."])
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
