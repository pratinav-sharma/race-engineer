import Foundation

@main struct PitTests {
    // One lap every 90 seconds. The rival crosses just before us on every lap.
    static func run(delta: Int32 = 400, at time: Double = 280,
                    disturbance: (inout Race, inout Int32, Int) -> Void = { _,_,_ in }) -> (PitStrategy,Race) {
        var strategy = PitStrategy()
        var r = Race()
        r.uid = 123; r.race = 1; r.active = 1; r.pos = 6; r.total = 14
        r.ideal = 8; r.latest = 10; r.rejoin = 13; r.wear = 40
        r.rivalCar = 2; r.rivalLastMS = 90_000; r.lastMS = UInt32(90_000+delta)
        r.intervals.7 = 15_000; r.intervals.8 = 9_000
        setPitLoss(&r,20_000)
        for tick in 0...540 {
            var event = Int32(ACCEPT)
            r.lap = 5 + Int32(tick/180)
            r.rivalLap = 5 + Int32((tick+2)/180)
            r.gap = 1000; r.aheadCar = r.lap == r.rivalLap ? r.rivalCar : 0
            let stamp = time - Double(540-tick)/2
            r.seen.1 = stamp; r.seen.2 = stamp; r.seen.10 = stamp
            disturbance(&r,&event,tick)
            strategy.observe(r,packet:2,event:event,at:stamp)
        }
        return (strategy,r)
    }

    static func main() {
        let (slower,base) = run()
        func assess(_ race: Race, life: Int? = 4) -> PitAssessment {
            slower.assess(race,at:280,lapsLeft:life)!
        }
        let clear = assess(base)
        precondition(clear.undercutCall.contains("Consider the undercut"))
        precondition(!clear.overcutCall.contains("Consider"))
        precondition(clear.trafficCall.contains("P7") && clear.trafficReason.contains("5.0s ahead"))
        precondition(clear.reason.contains("P13"))
        precondition(slower.assess(base,at:281,lapsLeft:3) == nil)
        var r = base
        r.seen.1 = 277
        precondition(slower.assess(r,at:280,lapsLeft:3) == nil)
        r = base
        setPitLoss(&r,0)
        let unknown = assess(r)
        precondition(unknown.trafficCall == "How many seconds do you lose in the pits?")
        precondition(unknown.trafficReason.contains("P13") && unknown.undercutCall == unknown.trafficCall)
        setPitLoss(&r,24_000)
        let tight = assess(r)
        precondition(tight.undercutCall.contains("risky") && tight.trafficCall.contains("Tight"))
        precondition(tight.call.contains("traffic") && tight.trafficReason.contains("0.0s behind"))
        setPitLoss(&r,25_000)
        precondition(assess(r).trafficCall.contains("uncertain"))
        r = base; r.trafficBehindMS = -1
        precondition(!assess(r).undercutCall.contains("Consider"))
        r = base; r.blocked = 8
        precondition(assess(r).call.contains("No pit window") && !assess(r).undercutCall.contains("Consider"))
        r = base; r.ideal = 10
        precondition(assess(r,life:2).call.contains("Wear target"))
        precondition(assess(r).undercutCall.contains("Reassess"))
        r = base; r.leftWing = 10
        precondition(assess(r).undercutCall.contains("wing"))
        r = base; r.rivalCar = 3; r.aheadCar = 3
        precondition(assess(r).undercutCall.contains("clean laps"))
        r = base; r.gap = 2001
        precondition(assess(r).undercutCall.contains("Outside"))
        precondition(assess(base,life:nil).undercutCall.contains("tire trend"))
        precondition(assess(base,life:0).undercutCall.contains("wear"))

        let (faster,fast) = run(delta:-200)
        let gaining = faster.assess(fast,at:280,lapsLeft:2)!
        precondition(gaining.overcutCall.contains("if they pit first"))
        precondition(!gaining.undercutCall.contains("Consider"))
        precondition(faster.assess(fast,at:280,lapsLeft:1)!.overcutCall.contains("margin"))
        r = fast; r.latest = r.lap
        precondition(!faster.assess(r,at:280,lapsLeft:4)!.overcutCall.contains("Consider"))
        let (neutral,even) = run(delta:199)
        precondition(!neutral.assess(even,at:280,lapsLeft:4)!.undercutCall.contains("Consider"))

        for key in [\Race.caution, \.red, \.rain, \.paused, \.pit] {
            var bad = base
            bad[keyPath:key] = 1
            precondition(slower.assess(bad,at:280,lapsLeft:5) == nil)
        }
        for change in 0..<10 {
            let (strategy,car) = run { lap,event,tick in
                switch change {
                case 0: lap.caution = tick == 295 ? 1 : 0
                case 1: lap.rivalInvalid = tick == 359 ? 1 : 0 // already on the next lap
                case 2: lap.invalidLap = tick == 200 ? 1 : 0
                case 3: if tick == 392 { event = Int32(CANCEL_CALL) }
                case 4: if tick == 503 { lap.rivalStops += 1 }
                case 5: if tick == 399 { lap.stops += 1 }
                case 6: if tick == 522 { lap.rivalCar = 5 }
                case 7: if tick == 360 { lap.rivalLastMS = 0 }
                case 8: if tick == 401 { lap.uid += 1 }
                default: if tick == 420 { lap.seen.1 = 0 }
                }
            }
            precondition(!strategy.assess(car,at:280,lapsLeft:3)!.undercutCall.contains("Consider"))
        }
        print("Pit checks passed — timing splits, traffic, undercut, overcut, wear, validity and resets.")
    }
}
