import Foundation

@main struct RacePlanTests {
    // Drives a race through the planner, one packet of each kind a second.
    struct Drive {
        var r = Race(), plan = RacePlan(), safety = SafetyCarPlan(), radio = PlanRadio()
        var time = 100.0, heard = [String]()
        var wear = 0.0
        var rate = [Int32(16):6.0,17:4,18:3]
        var spares: [(compound: Int32, life: Int32, usable: Int32, delta: Int32, wear: Int32)]

        init(total: Int32, _ spares: [(Int32,Int32,Int32,Int32,Int32)], fitted: Int32 = 17) {
            self.spares = spares.map { (compound:$0.0,life:$0.1,usable:$0.2,delta:$0.3,wear:$0.4) }
            r.uid = 5; r.race = 1; r.active = 1; r.player = 2; r.pos = 6; r.lap = 1; r.total = total
            r.trackLength = 5000; r.compound = fitted; r.pitLossMS = 22_000; r.trackId = 3
            // The game cannot be the source of any answer here unless a test sets it.
            sendSets()
        }
        mutating func sendSets() {
            let fitted = r.compound, spares = spares
            withUnsafeMutableBytes(of:&r.sets) { raw in
                let all = raw.bindMemory(to:TyreSet.self)
                for i in all.indices {
                    all[i] = i == 0 ? TyreSet(compound:fitted,available:1,fitted:1,life:20)
                        : i <= spares.count ? TyreSet(compound:spares[i-1].compound,available:1,fitted:0,life:spares[i-1].life) : TyreSet()
                }
            }
            withUnsafeMutableBytes(of:&r.paces) { raw in
                let all = raw.bindMemory(to:SetPace.self)
                for i in all.indices {
                    all[i] = i > 0 && i <= spares.count ? SetPace(wear:spares[i-1].wear,usable:spares[i-1].usable,deltaMS:spares[i-1].delta) : SetPace()
                }
                all[0].usable = fitted == 16 ? 12 : fitted == 17 ? 18 : 24
            }
        }
        mutating func send() {
            time += 1
            r.seen.1 = time; r.seen.2 = time; r.seen.7 = time; r.seen.10 = time; r.seen.12 = time
            let w = Float(wear)
            r.wearExact = (w,w-1 < 0 ? 0 : w-1,w*0.8,w*0.7); r.wear = Int32(w)
            for packet in [1,2,7,10,12] {
                plan.observe(r,packet:packet,needsChange:safety.needsChange(r),from:safety.boxLap(r),at:time)
                plan.apply(to:&r)
            }
            safety.observe(r,lapsLeft:nil,at:time)
            if let call = radio.next(plan.current(r),race:r,clear:r.caution == 0,quiet:false) { heard.append("L\(r.lap) "+call.call) }
        }
        mutating func lap(pit: Int32? = nil, caution: Bool = false) {
            for part in 0..<4 {
                r.lapDistance = Float(part)*1250+10
                r.caution = caution ? 1 : 0
                send()
                wear += rate[r.compound]!/4*(caution ? 0.3 : 1)
            }
            if let pit {
                r.pit = 1; setRacePlan(&r,-1,0,0,0); r.blocked = r.ideal != 0 ? r.ideal : -1; r.lapDistance = 4900; send()
                r.stops += 1; r.lap += 1; r.compound = pit; r.age = 0; wear = 0
                if let i = spares.firstIndex(where: { $0.compound == pit }) { spares.remove(at:i) }
                sendSets(); r.lapDistance = 100; send()
                r.pit = 0; send()
            } else {
                r.lap += 1; r.age += 1; r.lapDistance = 10
            }
            r.lastMS = 90_000
        }
        var stops: [RacePlan.Stop] { plan.current(r)?.best.stops ?? [] }
    }
    typealias Stop = RacePlan.Stop

    static func oneStop() {
        var d = Drive(total:26,[(18,26,24,600,0),(16,12,12,-600,0),(17,18,18,0,0)])
        d.lap(); d.send()
        precondition(d.plan.choice == nil && d.r.ownPlan == 0) // One lap proves nothing.
        d.lap(); d.send()
        let first = d.plan.choice!
        precondition(first.best.stops.count == 1 && first.measuredLaps == 2,"\(first)")
        precondition(first.other?.stops.count == 2 && first.margin! > 0)
        // The whole app now follows it.
        precondition(d.r.ownPlan == 1 && Int(d.r.ideal) == first.best.stops[0].lap && d.r.latest >= d.r.ideal)
        var spoken = [CChar](repeating:0,count:256)
        precondition(radioLine(&d.r,22,d.time,&spoken,256) > 0)
        precondition(String(cString:spoken).hasPrefix("Planned stop lap \(d.r.ideal) for "),String(cString:spoken))
        // A steady race hears it once and the plan holds still.
        let stop = first.best.stops[0]
        while Int(d.r.lap) < stop.lap { d.lap(); d.send() }
        precondition(d.stops.map(\.compound) == [stop.compound] && abs(d.stops[0].lap-stop.lap) <= 1,"\(d.stops)")
        precondition(d.heard.count == 1 && d.heard[0].hasPrefix("L3 One stop."),"\(d.heard)")
        while Int(d.r.lap) < d.stops[0].lap { d.lap(); d.send() }
        d.lap(pit:stop.compound)
        precondition(d.stops.isEmpty && d.plan.current(d.r) != nil && d.r.ownPlan == 1 && d.r.ideal == 0,"\(String(describing:d.plan.choice))")
        precondition(d.plan.choice!.advice(at:Int(d.r.lap)).call == "No more stops. These tires reach the finish.")
        precondition(radioLine(&d.r,22,d.time,&spoken,256) > 0 && String(cString:spoken) == "No more stops planned.")
        while d.r.lap < 25 { d.lap() }
        precondition(d.heard.count == 1,"\(d.heard)")
        d.lap(); d.send()
        precondition(d.plan.choice == nil && d.r.ownPlan == 0) // Final lap.
    }

    static func twoStops() {
        // Heavy wear and only softs and mediums left: one stop cannot reach the finish.
        var d = Drive(total:36,[(16,12,12,-600,0),(17,18,18,0,0),(17,18,18,0,0)])
        d.lap(); d.lap(); d.send()
        let plan = d.plan.choice!
        precondition(plan.best.stops.count == 2 && plan.other == nil,"\(plan)")
        precondition(plan.advice(at:3).call.hasPrefix("Two stops. "))
        precondition(plan.advice(at:3).reason.hasPrefix("No other plan works"))
        precondition(Set(plan.best.stops.map(\.compound)).contains(16)) // The second compound is still owed.
        // Take away the sets and no plan is invented.
        var empty = Drive(total:36,[])
        empty.lap(); empty.lap(); empty.send()
        precondition(empty.plan.choice == nil && empty.r.ownPlan == 0)
    }

    static func rules() {
        // A short race has no compulsory stop, and wear allows none.
        var d = Drive(total:8,[(16,12,12,-600,0)])
        d.lap(); d.lap(); d.send()
        precondition(d.plan.choice!.best.stops.isEmpty && d.plan.choice!.advice(at:3).call.hasPrefix("No stop needed."))
        // The game planning a stop shows that one is compulsory.
        d = Drive(total:8,[(16,12,12,-600,0)])
        d.r.gameIdeal = 4
        d.lap(); d.lap(); d.send()
        precondition(d.stops.count == 1 && d.stops[0].compound == 16)
        // Only the fitted compound is left, so the rule cannot be met.
        d = Drive(total:20,[(17,18,18,0,0)])
        d.lap(); d.lap(); d.send()
        precondition(d.plan.choice == nil)
        // Running a wet tire lifts the rule.
        d.r.compound = 7; d.send(); d.r.compound = 17
        d.lap(); d.lap(); d.send()
        precondition(d.plan.choice != nil)
    }

    static func changes() {
        var d = Drive(total:26,[(18,26,24,600,0),(16,12,12,-600,0),(17,18,18,0,0)])
        d.lap(); d.lap(); d.send()
        let before = d.stops
        // The safety car holds the plan, and rain hands the window back to the game.
        d.lap(caution:true)
        precondition(d.stops == before && d.r.ownPlan == 1)
        d.r.caution = 0; d.r.gameIdeal = 15; d.r.gameLatest = 17
        d.r.rain = 1; d.send()
        precondition(d.plan.choice == nil && d.r.ownPlan == 0 && d.r.ideal == 15)
        d.r.rain = 0; d.lap(); d.send()
        precondition(d.r.ownPlan == 1)
        // Far heavier wear than the start of the race changes the plan without chatter.
        let calls = d.heard.count
        d.rate = [16:14,17:11,18:9]
        for _ in 0..<4 { d.lap(); d.send() }
        precondition((calls+1...calls+2).contains(d.heard.count) && d.heard.last!.contains("New plan."),"\(d.heard)")
        // A new session starts clean.
        d.r.uid = 6; d.send()
        precondition(d.plan.choice == nil)
    }

    static func safetyCarAgrees() {
        var d = Drive(total:26,[(18,26,24,600,0),(16,12,12,-600,0),(17,18,18,0,0)])
        d.lap(); d.lap(); d.send()
        while Int(d.r.lap) < d.stops[0].lap-2 { d.lap(); d.send() }
        let name = SafetyCarPlan.name(d.stops[0].compound)
        precondition(d.safety.advice(d.r,at:d.time)!.call == "Box for \(name) if there's a safety car.")
    }

    static func reviewed() {
        // A served game target stays silent when our plan is withdrawn.
        var d = Drive(total:26,[(18,26,24,600,0),(16,12,12,-600,0),(17,18,18,0,0)])
        d.r.gameIdeal = 18; d.r.gameLatest = 20
        d.lap(); d.lap(); d.send()
        while Int(d.r.lap) < d.stops[0].lap { d.lap(); d.send() }
        let tire = d.stops[0].compound
        d.lap(pit:tire)
        precondition(d.r.ownPlan == 1 && d.r.ownStops == 0 && d.r.blocked == 0)
        // Nothing else asks for a stop our plan has dropped.
        precondition(d.safety.owed(d.r) == nil)
        precondition(PitStrategy().assess(d.r,at:d.time,lapsLeft:nil)?.call == "No more stops planned.")
        setRacePlan(&d.r,-1,0,0,0)
        precondition(d.r.blocked == 18 && windowOK(&d.r,d.time) == 0)

        // A signal gap keeps the plan and the wear behind it.
        d = Drive(total:26,[(18,26,24,600,0),(16,12,12,-600,0),(17,18,18,0,0)])
        d.lap(); d.lap(); d.send()
        let before = d.stops
        d.time += 8; d.send()
        precondition(d.stops == before && !before.isEmpty)
        // Reopening after a stop does not demand a second compound again.
        d = Drive(total:26,[(17,18,18,0,0),(18,26,24,600,0)],fitted:18)
        d.r.lap = 16; d.r.stops = 1
        d.lap(); d.lap(); d.lap(); d.send()
        precondition(d.stops.isEmpty && d.r.ownPlan == 1)
        // Every call names the plan's tire, even one already used.
        d.safety = SafetyCarPlan(); d.r.stops = 0; d.r.compound = 17; d.sendSets()
        setRacePlan(&d.r,2,Int32(d.r.lap+1),Int32(d.r.lap+2),17)
        let set = d.safety.nextSet(d.r,laps:19,at:d.time)
        precondition(set.compound == 17 && !set.covers)
    }

    static func secondReview() {
        // A sprint needs no stop, and gentle wear means it gets none.
        var d = Drive(total:20,[(16,12,12,-600,0)])
        d.rate = [16:3,17:2,18:1.5]; d.r.sprint = 1
        d.lap(); d.lap(); d.send()
        precondition(d.stops.isEmpty && d.r.staysOut)
        // The safety car and the race screen trust a plan that runs just past 65%.
        d.safety.observe(d.r,lapsLeft:2,at:d.time)
        d.r.lap = 14; d.wear = 66; d.send()
        precondition(d.r.staysOut == (d.plan.choice?.stretched == false))
        d.r.caution = 1
        setRacePlan(&d.r,0,0,0,0)
        precondition(!d.safety.advice(d.r,at:d.time)!.reason.contains("not expected"))
        d.r.ownWorn = 1
        precondition(d.safety.advice(d.r,at:d.time)!.reason.contains("not expected"))
        // A race joined in the wet after a stop says nothing about the next one.
        var plan = SafetyCarPlan(), r = d.r
        r.caution = 0; r.rain = 1; r.stops = 1; r.compound = 7
        plan.observe(r,lapsLeft:nil,at:d.time)
        r.uid = 77; r.rain = 0; r.stops = 0; r.compound = 17
        plan.observe(r,lapsLeft:nil,at:d.time)
        precondition(plan.needsChange(r))
    }

    static func demo() {
        var live = Race(), plan = RacePlan(), safety = SafetyCarPlan(), radio = PlanRadio(), heard = [String]()
        var bytes = [UInt8](repeating:0,count:1460)
        for tick in 0..<580 {
            let time = 1+Double(tick)/10
            for id: Int32 in [1,6,7,10,11,12,2] {
                let n = strategyPacket(Int32(tick),id,&bytes,1460)
                if n == 0 { continue }
                precondition(feed(&live,&bytes,n,time) > 0)
                plan.observe(live,packet:Int(id),needsChange:safety.needsChange(live),from:safety.boxLap(live),at:time)
                plan.apply(to:&live)
            }
            safety.observe(live,lapsLeft:nil,at:time)
            if let call = radio.next(plan.current(live),race:live,clear:true,quiet:false) { heard.append("\(live.lap) "+call.call) }
            if live.lap == 4 { precondition(windowOK(&live,time) != 0 && live.ideal == 4) }
        }
        precondition(heard.first == "3 One stop. Softs next lap.","\(heard)")
    }

    // Real wear and lap times wander. The driver must not hear the plan flip back and forth.
    static func steady() {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33)/Double(1<<31)*2-1 }
        var calls = 0, worst = 0
        for race in 0..<60 {
            var d = Drive(total:Int32(20+race%4*10),[(18,40,30,600,0),(16,14,14,-600,0),(17,22,22,0,0),(16,14,14,-500,6)])
            let scale = 26/Double(d.r.total)*(1+0.2*random())
            while d.r.lap < d.r.total {
                for (tire,usual) in [(Int32(16),6.0),(17,4),(18,3)] { d.rate[tire] = usual*scale*(1+0.15*random()) }
                if let stop = d.stops.first, stop.lap == Int(d.r.lap) { d.lap(pit:stop.compound) } else { d.lap() }
                d.r.lastMS = UInt32(90_000+500*random())
                d.send()
                precondition(d.wear < 80)
            }
            calls += d.heard.count; worst = max(worst,d.heard.count)
        }
        print("Noisy races: \(calls) plan calls in 60 races, at most \(worst) in one.")
        precondition(worst <= 4 && calls <= 120)
    }

    static func speed() {
        var d = Drive(total:78,[(18,40,40,600,0),(18,40,40,600,0),(16,20,20,-600,0),(16,20,20,-600,0),(17,30,30,0,0),(17,30,30,0,0)])
        d.rate = [16:3.5,17:2.3,18:1.7]
        d.lap(); d.lap()
        let start = Date()
        d.send()
        let ms = Date().timeIntervalSince(start)*1000
        precondition(d.plan.choice != nil)
        print(String(format:"Longest race planned in %.0f ms.",ms))
    }

    static func main() {
        oneStop(); twoStops(); rules(); changes(); safetyCarAgrees(); reviewed(); secondReview(); demo(); steady(); speed()
        print("Race plan checks passed — one stop, two stops, rules, changes, safety car, demo.")
    }
}
