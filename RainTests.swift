import Foundation

// Whole races through the real decoder, then the decisions one at a time.
@main struct RainTests {
    static var failed = 0
    // Report every failure in one run.
    static func check(_ ok: Bool, _ detail: @autoclosure () -> String = "", line: Int = #line) {
        if !ok { failed += 1; print("RainTests.swift:\(line) failed. \(detail())") }
    }

    static func main() {
        rehearsal()
        forecasts()
        slicks()
        intermediates()
        wets()
        cautions()
        limits()
        reviewed()
        speech()
        guard failed == 0 else { exit(1) }
        print("Rain checks passed — forecast, tire changes, pace evidence, safety car, limits, speech and demo.")
    }

    // MARK: The demo race

    static func rehearsal() {
        var race = Race(), plan = SafetyCarPlan(), rain = RainPlan(), radio = RainRadio(), tracker = CallTracker()
        var lines = [(lap: Int, text: String)](), kinds = Set<String>()
        var bytes = [UInt8](repeating:0,count:1460)
        for tick in 0..<1020 {
            let time = 10+Double(tick)/10
            for id: Int32 in [1,6,7,10,12,2] {
                let n = rainPacket(Int32(tick),id,&bytes,1460)
                guard n > 0 else { continue }
                check(feed(&race,bytes,n,time) > 0)
                rain.observe(race,packet:Int(id),at:time)
            }
            plan.observe(race,lapsLeft:nil,at:time)
            var s = RaceSituation.read(race,at:time,goal:.automatic)
            s?.weather = rain.call(race,plan:plan,lapsLeft:nil,at:time)
            if race.pit == 0, let line = radio.next(s?.weather,race:race,at:time,clear:true,order:true,quiet:false) {
                lines.append((Int(race.lap),line))
            }
            kinds.insert("\(tracker.observe(Board(race,time,trends:(nil,nil)),situation:s,advice:nil,pit:nil,forecast:nil,tactics:true,demo:true,at:time).kind)")
        }
        if CommandLine.arguments.contains("--print") { lines.forEach { print("L\($0.lap)  \($0.text)") } }
        
        func spoken(_ text: String) -> Int? { lines.first { $0.text.contains(text) }?.lap }
        // Warned before the planned lap 4 stop, so the player never takes new slicks.
        check(spoken("don't take new slicks")! <= 3,"\(lines)")
        check(spoken("for inters") == 6,"\(lines)")
        check(spoken("Rain has stopped")! >= 9)
        check((spoken("for softs") ?? spoken("for mediums")) == 11,"\(lines)")
        check(lines.filter { $0.text.hasPrefix("Box") }.count == 2 && lines.count <= 7,"\(lines)")
        check(kinds.isSuperset(of:["rain","box"]))
    }

    // MARK: A race built by hand

    // P6 on lap 10 of 30, on mediums, with everyone lapping in 90 seconds.
    struct Track {
        var r = Race(), rain = RainPlan(), plan = SafetyCarPlan()
        var time = 100.0
        init(total: Int32 = 30, compound: Int32 = 17) {
            r.uid = 5; r.race = 1; r.active = 1; r.player = 0; r.pos = 6; r.lap = 1; r.total = total
            r.compound = compound; r.age = 1; r.wear = 20; r.trackLength = 5000; r.lapDistance = 1000
            for i in 0..<6 { car(i) { $0 = Car(position:Int32(6+i),lap:1,pit:0,stops:0,active:1,gap:3000,lastMS:0,compound:compound,age:1,penalties:0,distance:0) } }
            sets([(17,15,true),(17,15,false),(18,22,false),(16,10,false),(7,15,false),(8,15,false)])
            weather(0)
            see(1)
        }
        mutating func car(_ slot: Int, _ change: (inout Car) -> Void) {
            withUnsafeMutableBytes(of:&r.field) { change(&$0.bindMemory(to:Car.self)[slot]) }
        }
        mutating func sets(_ list: [(Int32,Int32,Bool)]) {
            withUnsafeMutableBytes(of:&r.sets) { raw in
                let all = raw.bindMemory(to:TyreSet.self)
                for i in all.indices { all[i] = i < list.count ? TyreSet(compound:list[i].0,available:1,fitted:list[i].2 ? 1 : 0,life:list[i].1) : TyreSet() }
            }
        }
        // The current weather, then samples as minutes, weather and chance.
        mutating func weather(_ now: Int32, _ later: [(Int32,Int32,Int32)] = [(5,0,5),(10,0,5),(15,0,5)]) {
            r.weather = now; r.rain = now >= 3 ? 1 : 0; r.forecasts = Int32(later.count)
            withUnsafeMutableBytes(of:&r.forecast) { raw in
                let all = raw.bindMemory(to:Forecast.self)
                for (i,p) in later.enumerated() { all[i] = Forecast(minutes:p.0,weather:p.1,chance:p.2) }
            }
            see(1)
        }
        mutating func see(_ packet: Int) {
            time += 0.05
            r.seen.1 = time; r.seen.2 = time; r.seen.7 = time; r.seen.10 = time; r.seen.12 = time
            rain.observe(r,packet:packet,at:time)
        }
        mutating func fit(_ slot: Int, _ compound: Int32) {
            car(slot) { $0.compound = compound }
            if slot == 0 { r.compound = compound }
        }
        // Everyone completes a lap in the given time, by slot. A missing slot repeats the first.
        mutating func lap(_ ms: Int32..., pits: Set<Int> = [], lineInLane: Bool = false) {
            for slot in pits { car(slot) { $0.pit = 1 } }
            if pits.contains(0) { r.pit = 1 }
            see(2)
            if !lineInLane { for slot in pits { car(slot) { $0.pit = 0; $0.stops += 1 } } }
            r.lap += 1; r.age += 1; r.lastMS = UInt32(ms[0])
            for i in 0..<6 { car(i) { $0.lap += 1; $0.lastMS = i < ms.count ? ms[i] : ms[0] } }
            if lineInLane {
                see(2)
                for slot in pits { car(slot) { $0.pit = 0; $0.stops += 1 } }
            }
            if pits.contains(0) { r.pit = 0; r.stops += 1; r.age = 0 }
            see(2)
            plan.observe(r,lapsLeft:nil,at:time)
        }
        mutating func dryLaps(_ n: Int = 9) { for _ in 0..<n { lap(90_000) } }
        var call: RainCall? { rain.call(r,plan:plan,lapsLeft:nil,at:time) }
        var caution: Advice? { rain.underCaution(r,plan:plan,lapsLeft:nil,at:time) }
    }
    // On intermediates after a wet spell, with a known dry pace.
    static func wetStint(_ code: Int32 = 3, on compound: Int32 = 7, pace: Int32 = 100_000) -> Track {
        var t = Track()
        t.dryLaps()
        t.weather(code)
        for i in 0..<6 { t.fit(i,compound) }
        t.r.stops = 1
        t.lap(118_000)
        t.lap(118_000)
        t.lap(pace)
        return t
    }

    static func forecasts() {
        var t = Track()
        t.dryLaps()
        check(t.call == nil && t.caution == nil)
        check(t.rain.answer(t.r,current:nil).call == "No rain expected for 15 minutes.")
        // An unlikely shower is shown but never drives a decision.
        t.weather(0,[(5,0,5),(10,3,40),(15,3,40)])
        check(t.call?.key == .possible && t.call?.overridesStop == false,"\(t.call as Any)")
        t.weather(0,[(5,0,5),(10,0,5),(15,3,70)])
        check(t.call?.key == .likely && t.call?.advice.call == "Rain likely within 15 minutes.","\(t.call as Any)")
        // The planned stop would come just before it.
        t.r.ideal = 14; t.r.latest = 16
        t.weather(0,[(5,0,5),(10,3,70),(15,3,70)])
        check(t.call?.key == .hold && t.call?.advice.move == .stayOut,"\(t.call as Any)")
        check(t.call!.advice.reason.contains("inters"),"\(t.call as Any)")
        t.r.wear = 66
        check(t.call?.key == .likely && t.call!.advice.reason.contains("won't last"),"\(t.call as Any)")
        t.r.wear = 20
        // Ten laps away is too long to stretch these tires.
        t.weather(0,[(5,0,5),(10,0,5),(15,3,70)])
        check(t.call?.key == .likely,"\(t.call as Any)")
        t.weather(0,[(5,4,80)])
        check(t.call!.advice.call.hasPrefix("Stay out. Heavy rain"),"\(t.call as Any)")
        // Rain after the flag is not our problem.
        t.r.total = 12; t.r.ideal = 0
        t.weather(0,[(5,0,5),(10,3,90)])
        check(t.call == nil && t.rain.answer(t.r,current:nil).call == "No rain before the finish.")
        t.r.forecasts = 0
        check(t.rain.answer(t.r,current:nil).call == "No weather forecast yet.")
    }

    static func slicks() {
        var t = Track()
        t.dryLaps()
        t.weather(3,[(5,3,80),(10,3,80),(15,3,80)])
        check(t.call?.key == .early && t.call?.advice.move == .stayOut,"\(t.call as Any)")
        t.lap(92_000)
        check(t.call?.key == .early && t.call!.advice.reason.contains("2% off"),"\(t.call as Any)")
        // Rivals change, but their pace decides, not the stop itself.
        t.fit(1,7); t.fit(2,7); t.see(7)
        check(t.call?.key == .watch,"\(t.call as Any)")
        var own = t
        own.lap(99_500)
        check(own.call?.key == .intermediates && own.call!.advice.call == "Box this lap for inters.","\(own.call as Any)")
        t.lap(95_000,118_000,118_000,95_000,95_000,95_000,pits:[1,2])
        check(t.call?.key == .watch,"\(t.call!)")
        t.lap(96_000,115_000,115_000,96_000,96_000,96_000) // Their out laps say nothing.
        check(t.call?.key == .watch,"\(t.call as Any)")
        t.lap(97_500,95_000,95_200,97_500,97_500,97_500)
        check(t.call?.key == .intermediates && t.call!.advice.reason.contains("2 cars on inters are"),"\(t.call!)")
        // One quick car is not enough.
        t = Track(); t.dryLaps(); t.weather(3,[(5,3,80),(10,3,80)])
        t.fit(1,7); t.lap(95_000); t.lap(95_000)
        t.lap(97_000,95_500,97_000,97_000,97_000,97_000)
        check(t.call?.key == .watch,"\(t.call!)")

        // A short shower is not worth two stops until slicks are hopeless.
        t = Track(); t.dryLaps(); t.weather(3,[(5,1,10),(10,1,10)])
        check(t.call!.advice.call == "Stay out. Shower should pass.","\(t.call as Any)")
        t.lap(100_000)
        check(t.call?.advice.move == .stayOut,"\(t.call as Any)")
        t.lap(112_000)
        check(t.call?.key == .intermediates,"\(t.call as Any)")

        // Heavy rain does not wait for a slow lap.
        t = Track(); t.dryLaps(); t.weather(4,[(5,4,90),(10,4,90)])
        check(t.call?.key == .wets,"\(t.call as Any)")
        t.weather(4,[(5,3,90),(10,3,90)])
        check(t.call?.key == .intermediates,"\(t.call as Any)")
        // Past the pit entry the call is for next time around.
        t.r.lapDistance = 4800
        check(t.call!.advice.call == "Box next lap for inters.","\(t.call as Any)")
        // No dry pace to compare with, as in a wet start on the wrong tires.
        t = Track(); t.weather(3,[(5,3,90)])
        check(t.call?.key == .early,"\(t.call as Any)")
        t.lap(105_000); t.car(0) { $0.pit = 0 }
        t.r.invalidLap = 1; t.lap(105_000); t.lap(105_000)
        check(t.call?.key == .intermediates,"\(t.call!)")
    }

    static func intermediates() {
        var t = wetStint()
        t.weather(3,[(5,3,80),(10,3,80),(15,3,80)])
        check(t.call?.key == .right && t.call!.settled,"\(t.call as Any)")
        // Drying. Wait for the crossover, then go.
        t.weather(1)
        check(t.call?.key == .drying,"\(t.call!)")
        t.lap(99_000)
        check(t.call?.key == .drying,"\(t.call as Any)")
        var own = t
        own.lap(97_000)
        check(own.call?.key == .slicks && own.call!.advice.move == .box,"\(own.call as Any)")
        // Cars already on slicks are the better guide.
        t.fit(1,16); t.fit(2,16)
        t.lap(99_000,118_000,118_000,99_000,99_000,99_000)
        t.lap(99_000,115_000,115_000,99_000,99_000,99_000)
        t.lap(99_000,96_000,96_500,99_000,99_000,99_000)
        check(t.call?.key == .slicks && t.call!.advice.reason.contains("cars on slicks"),"\(t.call!)")
        // More rain on the way keeps us out.
        t.weather(1,[(5,3,80),(10,3,80)])
        check(t.call?.key == .right && t.call!.advice.call.contains("More rain"),"\(t.call as Any)")

        // Worn intermediates: replace them, unless slicks are nearly due.
        t = wetStint(); t.r.wear = 70
        t.weather(3,[(5,3,80),(10,3,80),(15,3,80)])
        t.sets([(7,15,true),(7,15,false),(16,10,false)])
        check(t.call?.key == .intermediates,"\(t.call as Any)")
        t.weather(3,[(5,3,80),(10,1,10),(15,1,10)])
        check(t.call!.advice.call == "Stay out. Save these tires.","\(t.call as Any)")

        // Heavier rain: only lap times or a storm justify full wets.
        t = wetStint(); t.weather(4,[(5,4,90),(10,4,90)])
        check(t.call?.key == .right,"\(t.call as Any)")
        t.lap(104_000)
        check(t.call?.key == .right,"\(t.call as Any)")
        t.lap(111_000)
        check(t.call?.key == .wets,"\(t.call as Any)")
        t = wetStint(); t.weather(5,[(5,5,90),(10,4,90)])
        check(t.call?.key == .right,"\(t.call as Any)")
        t.lap(101_000)
        check(t.call?.key == .wets,"\(t.call as Any)")
    }

    static func wets() {
        var t = wetStint(4,on:8,pace:108_000)
        t.weather(4,[(5,4,90),(10,4,90)])
        check(t.call?.key == .right,"\(t.call as Any)")
        t.weather(3,[(5,3,90),(10,3,90)])
        check(t.call?.key == .right,"\(t.call as Any)")
        t.lap(107_000)
        check(t.call?.key == .intermediates,"\(t.call as Any)")
        t.weather(3,[(5,3,90),(10,4,90)])
        check(t.call?.key == .right,"\(t.call as Any)")
        // Any wet weather tire lifts the two-compound rule.
        check(!t.plan.needsChange(t.r))
        t.fit(0,17); t.lap(95_000)
        check(!t.plan.needsChange(t.r))
        var dry = Track(); dry.dryLaps()
        check(dry.plan.needsChange(dry.r))
    }

    static func cautions() {
        // Light rain is enough when the stop is cheap.
        var t = Track(); t.dryLaps(); t.weather(3,[(5,3,80),(10,3,80)])
        check(t.call?.key == .early,"\(t.call as Any)")
        check(t.caution!.call == "Box for inters if there's a safety car.")
        t.r.caution = 1
        check(t.caution!.call == "Box this lap for inters.")
        t.r.caution = 0
        // Right tires already.
        t = wetStint(); t.weather(3,[(5,3,80),(10,3,80)])
        check(t.caution!.call == "Stay out if there's a safety car.")
        t.r.caution = 2
        check(t.caution!.move == .stayOut)
        // Rain is close, so new slicks under the safety car would be wasted.
        t = Track(); t.dryLaps(); t.r.ideal = 12
        t.weather(0,[(5,3,80),(10,3,80)])
        check(t.caution!.move == .stayOut && t.caution!.reason.contains("waste"))
        t.weather(0,[(5,0,5),(10,0,5),(15,3,80)])
        check(t.caution == nil)
        // Drying and nearly at the crossover.
        t = wetStint(); t.weather(1)
        t.r.caution = 1
        check(t.caution!.move == .box,"\(t.caution!)")
    }

    static func limits() {
        var t = Track(); t.dryLaps(); t.weather(3,[(5,3,80),(10,3,80)]); t.lap(100_000)
        check(t.call?.key == .intermediates,"\(t.call as Any)")
        // Not worth it near the finish, unless the rain is heavy.
        t.r.total = t.r.lap+2
        check(t.call?.key == .late && t.call!.advice.move == .stayOut,"\(t.call as Any)")
        t.weather(4,[(5,4,90)])
        check(t.call?.advice.move == .box,"\(t.call as Any)")
        t.r.total = t.r.lap
        check(t.call?.key == .late,"\(t.call as Any)")
        t.r.total = 30
        // Only what is in the garage.
        t.sets([(17,15,true),(8,15,false)])
        t.weather(3,[(5,3,80),(10,3,80)])
        check(t.call?.key == .wets,"\(t.call as Any)")
        t.sets([(17,15,true)])
        check(t.call?.key == .late && t.call!.advice.reason.contains("No inters"),"\(t.call as Any)")
        // No decision without live, normal racing.
        for key in [\Race.paused,\.red,\.pit] {
            var stopped = t
            stopped.r[keyPath:key] = 1
            check(stopped.call == nil)
        }
        var stale = t; stale.r.seen.7 = 1
        check(stale.call == nil)
        stale = t; stale.r.uid = 6
        check(stale.call == nil)
        // A flashback must not judge tires by a lap that no longer happened.
        t = Track(); t.dryLaps(); t.weather(3,[(5,3,80),(10,3,80)]); t.lap(100_000)
        t.r.lap -= 1
        for i in 0..<6 { t.car(i) { $0.lap -= 1 } }
        t.see(2)
        check(t.call?.key == .early,"\(t.call!)")
    }

    // Cases found in code review.
    static func reviewed() {
        let steady: [(Int32,Int32,Int32)] = [(5,3,80),(10,3,80),(15,3,80)]
        // Just back on slicks in light rain is not two laps without a clean lap.
        var t = wetStint(); t.weather(3,steady)
        t.lap(100_000); t.lap(100_000)
        t.fit(0,16); t.lap(118_000,pits:[0]); t.see(7)
        check(t.call?.key == .early || t.call?.key == .watch,"\(t.call as Any)")
        t.lap(118_000)
        check(t.call?.advice.move == .stayOut,"\(t.call as Any)")

        // Rivals crossing the line inside the pit lane are judged on their first flying lap.
        t = Track(); t.dryLaps(); t.weather(3,steady)
        t.fit(1,7); t.fit(2,7)
        t.lap(95_000,118_000,118_000,95_000,95_000,95_000,pits:[1,2],lineInLane:true)
        t.lap(96_000,115_000,115_000,96_000,96_000,96_000)
        check(t.call?.key == .watch,"\(t.call as Any)")
        t.lap(97_500,95_000,95_200,97_500,97_500,97_500)
        check(t.call?.key == .intermediates,"\(t.call as Any)")

        // The safety car is coming in, so the cheap stop has gone. Heavy rain still needs it.
        t = Track(); t.dryLaps(); t.weather(3,steady)
        t.r.caution = 1
        check(t.caution?.move == .box)
        t.r.returning = 1
        check(t.caution?.move == .stayOut,"\(t.caution as Any)")
        t.weather(4,[(5,4,90)])
        check(t.caution?.move == .box)

        // Asked in the pit lane while it rains.
        t = wetStint(4); t.weather(4,[(5,4,90),(10,1,10),(15,1,10)]); t.r.pit = 1
        check(t.call == nil && t.rain.answer(t.r,current:nil).call == "Heavy rain now. Should stop within 10 minutes.")

        // A wet start still learns the dry pace once lap times settle.
        t = Track(compound:7); t.weather(3,steady); t.lap(100_000); t.weather(1)
        for i in 0..<6 { t.fit(i,17) }
        for ms: Int32 in [118_000,115_000,97_000,93_000,90_500,90_000,90_000] { t.lap(ms) }
        t.weather(3,steady); t.lap(93_000); t.lap(93_000); t.lap(93_000)
        check(t.call?.key == .early && t.call!.advice.reason.contains("off dry pace"),"\(t.call as Any)")

        // A stop we owe is not skipped because it won't win its time back.
        t = Track(total:12); t.dryLaps(6); t.r.ideal = 10; t.r.latest = 11; t.lap(90_000)
        t.weather(3,[(5,3,80)]); t.lap(100_000); t.lap(100_000)
        check(t.r.lap == 10 && t.plan.needsChange(t.r) && t.call?.advice.move == .box,"\(t.call as Any)")

        // A small measured gain must not hide the pace rule.
        t = wetStint(); t.weather(1)
        t.r.total = t.r.lap+16
        t.fit(1,16); t.fit(2,16)
        t.lap(97_000,118_000,118_000,97_000,97_000,97_000)
        t.lap(97_000,115_000,115_000,97_000,97_000,97_000)
        t.lap(95_000,94_000,94_000,95_000,95_000,95_000)
        check(t.call?.key == .slicks,"\(t.call as Any)")

        // The rain stops while we are still on slicks and the track is soaked.
        t = Track(); t.dryLaps(); t.weather(3,steady)
        t.fit(1,7); t.fit(2,7)
        t.lap(98_000,118_000,118_000,98_000,98_000,98_000)
        t.lap(98_000,115_000,115_000,98_000,98_000,98_000)
        t.weather(1)
        check(t.call?.key == .right && t.call!.advice.call.contains("drying"),"\(t.call as Any)")
        t.lap(103_000,97_000,97_000,103_000,103_000,103_000)
        check(t.call?.key == .intermediates,"\(t.call as Any)")
        t.lap(91_000,97_000,97_000,91_000,91_000,91_000)
        check(t.call == nil)

        // Worn slicks in the rain are changed, or the planned stop stands if it will soon dry.
        t = Track(); t.dryLaps(); t.weather(3,steady); t.lap(93_000); t.r.wear = 72
        check(t.call?.key == .intermediates)
        t.weather(3,[(5,1,10),(10,1,10)])
        check(t.call?.key == .early && t.call?.overridesStop == false)

        // Near-certain rain behind a weak early sample still counts, in the pit lane too.
        t = Track(); t.dryLaps(); t.r.ideal = 12
        t.weather(0,[(5,3,35),(10,3,90)])
        check(t.call?.key == .hold,"\(t.call as Any)")
        t.r.pit = 1
        check(t.rain.answer(t.r,current:nil).call == "Rain likely within 10 minutes.")

        // Slicks proven quicker count most when the rain is about to stop.
        t = wetStint(); t.weather(3,[(5,1,10),(10,1,10)])
        t.fit(1,16); t.fit(2,16)
        t.lap(99_000,118_000,118_000,99_000,99_000,99_000)
        t.lap(99_000,115_000,115_000,99_000,99_000,99_000)
        t.lap(99_000,96_000,96_000,99_000,99_000,99_000)
        check(t.call?.key == .slicks,"\(t.call as Any)")

        // Never swap worn wets for inters in a storm.
        t = wetStint(5,on:8); t.weather(5,[(5,5,90),(10,5,90)]); t.r.wear = 75
        t.sets([(8,15,true),(7,15,false)])
        check(t.call?.advice.move == .stayOut,"\(t.call as Any)")

        // A second shower has its own pace on inters.
        t = wetStint(3,pace:96_000); t.weather(1); t.lap(100_000)
        t.weather(4,[(5,4,90),(10,4,90)]); t.lap(108_000); t.lap(108_000)
        check(t.call?.key == .right,"\(t.call as Any)")

        // The last lap on the right tires leaves room to attack.
        t = wetStint(); t.weather(3,steady); t.r.total = t.r.lap
        check(t.call?.key == .right && t.call?.slippery == false)

        // A stop still owed is not hidden while the track dries.
        t = Track(); t.dryLaps(); t.weather(3,steady); t.r.ideal = 12; t.lap(98_000); t.weather(1)
        check(t.call?.advice.call == "Stay out. Track is drying." && t.call?.overridesStop == false,"\(t.call as Any)")

        // Rain during a safety car changes the tires, so the box call is spoken again.
        var radio = CautionRadio()
        radio.announced(.box,stops:0)
        check(!radio.changed(.box,stops:0,at:1,clear:true) && !radio.changed(.box,wet:true,stops:0,at:2,clear:true))
        check(radio.changed(.box,wet:true,stops:0,at:5.1,clear:true) && !radio.changed(.box,wet:true,stops:0,at:9,clear:true))
    }

    static func speech() {
        var r = Race()
        r.uid = 1
        let early = RainCall(.early,.stayOut,"Stay out for now.","",say:"Light rain.")
        let box = RainCall(.intermediates,.box,"Box this lap for inters.","")
        let right = RainCall(.right,.stayOut,"Stay out. Right tires.","")
        let likely = RainCall(.likely,.monitor,"Rain likely within 5 minutes.","",overrides:false)
        var radio = RainRadio()
        func run(_ call: RainCall?, _ from: Double, _ seconds: Double, clear: Bool = true, order: Bool = true, quiet: Bool = false) -> [String] {
            stride(from:from,to:from+seconds,by:0.1).compactMap { radio.next(call,race:r,at:$0,clear:clear,order:order,quiet:quiet) }
        }
        check(run(right,0,10).isEmpty) // Nothing changed, so nothing to say.
        radio = RainRadio()
        check(run(likely,0,10) == ["Rain likely within 5 minutes."])
        check(run(nil,10,3).isEmpty && run(likely,13,3).isEmpty) // A flicker.
        check(run(early,20,10) == ["Light rain."])
        check(run(box,30,1).isEmpty == false || run(box,31,2) == ["Box this lap for inters."])
        check(run(box,34,60).isEmpty)
        r.stops = 1
        check(run(right,100,20).isEmpty) // We stopped, so the order is done.
        r.stops = 0; radio = RainRadio()
        _ = run(box,0,5)
        check(run(right,5,20) == ["Stay out. Right tires."]) // An order must be taken back.
        radio = RainRadio()
        _ = run(box,0,5)
        check(run(nil,5,10,quiet:true) == ["Stay out. The rain has stopped."]) // So must one the weather overtook.
        radio = RainRadio()
        radio.announced(.intermediates,r,at:0)
        check(run(box,0,20).isEmpty) // The lap call already gave it.
        radio = RainRadio()
        check(run(early,0,10,quiet:true).isEmpty && run(box,10,5,quiet:true).count == 1)
        radio = RainRadio()
        check(run(box,0,5,clear:false,order:true).count == 1)
        radio = RainRadio()
        check(run(early,0,5,clear:false).isEmpty && run(early,5,2).count == 1)
        radio = RainRadio()
        _ = run(likely,0,5)
        check(run(nil,20,10) == ["Rain is no longer expected soon."])
    }
}
