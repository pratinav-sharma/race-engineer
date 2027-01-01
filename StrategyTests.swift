import Foundation

@main struct StrategyTests {
    static func testIntervals() {
        var r = Race()
        r.uid = 88; r.active = 1; r.race = 1; r.pos = 6; r.lap = 3; r.total = 15
        r.aheadCar = 3; r.behindCar = 2
        var history = GapHistory()
        func sample(_ tick: Int, _ ahead: Int32, _ rear: Int32) {
            let time = 10 + Double(tick)/10
            r.seen.1 = time; r.seen.2 = time; r.gap = ahead; r.behind = rear
            history.record(r,at:time)
        }
        for i in 0...60 {
            sample(i,i == 58 ? 4200 : 1800-Int32(i)*8,1300+Int32(i)*6)
            if i == 30 { precondition(history.changes(at:13).ahead == nil) }
        }
        let changes = history.changes(at:16)
        precondition(changes.ahead == .closing(4) && changes.behind == .opening(3))
        precondition(history.changes(at:16.5).ahead == nil)
        var s = RaceSituation.read(r,at:16,goal:.automatic)!
        s.frontTrend = changes.ahead; s.rearTrend = changes.behind
        precondition(s.choices(for:.trendAhead)[0].call == "We gained 4 tenths in five seconds.")
        precondition(s.choices(for:.trendBehind)[0].call == "Car behind lost 3 tenths in five seconds.")
        precondition(GapChange.closing(5).reply(ahead:false).call.hasPrefix("Car behind gained"))
        precondition(GapChange.opening(5).reply(ahead:true).call.hasPrefix("We lost"))
        s.charge = 75; s.wing = 0; s.wear = 25; s.ahead = 800
        let request = StrategyRequest(initial:s,topic:.battle,started:16,selection:1,ready:true)
        precondition(request.result(at:17,current:s)?.usedAI == true)
        var changed = s
        changed.frontTrend = .opening(3)
        precondition(request.result(at:17,current:changed)?.usedAI == false)
        changed.frontTrend = nil
        precondition(request.result(at:17,current:changed)?.usedAI == false)
        r.aheadCar = 4
        sample(61,1200,1666)
        precondition(history.changes(at:16.1).ahead == nil && history.changes(at:16.1).behind != nil)
        precondition(!s.compatible(with:RaceSituation.read(r,at:16.1,goal:.automatic)!))
        r.caution = 1
        sample(62,1200,1600)
        precondition(history.changes(at:16.2).behind == nil)
        r.caution = 0
        for i in 63...123 {
            sample(i,(88...98).contains(i) ? 1500 : 1000, 900+Int32(i%3)*10)
        }
        precondition(history.changes(at:22.3).ahead == .variable)
        precondition(history.changes(at:22.3).behind == .steady)
        sample(130,1100,910)
        precondition(history.changes(at:23).ahead == nil)
        for i in 131...191 { sample(i,1100,910) }
        precondition(history.changes(at:29.1).ahead == .steady)
        r.lap += 1
        sample(192,1200,910)
        precondition(history.changes(at:29.2).ahead == nil)
        print("Interval checks passed — direction, outlier, reversal, freshness, rival swap, caution and lap.")
    }

    static func main() async {
        testIntervals()
        var r = Race()
        r.uid = 101
        r.race = 1; r.active = 1; r.lap = 4; r.total = 15; r.pos = 6
        r.gap = 690; r.behind = 3000
        r.energy = 3_100_000
        r.seen.1 = 10; r.seen.2 = 10; r.seen.7 = 10; r.seen.10 = 10
        func read() -> RaceSituation { RaceSituation.read(r,at:10,goal:.automatic)! }
        func first() -> Advice.Move { read().choices(for:.battle)[0].move }
        let original = read()
        precondition(first() == .attack)
        r.behind = 500
        precondition(first() == .defend && !original.compatible(with:read()))
        r.energy = 300_000
        precondition(first() == .recharge)
        r.lap = 15
        precondition(first() != .recharge)
        r.lap = 4; r.energy = 3_100_000
        r.pos = 3; r.behind = 1400
        precondition(first() == .protect)
        precondition(RaceSituation.read(r,at:10,goal:.attack)!.choices(for:.battle)[0].move == .attack)
        r.pos = 6; r.behind = 0
        precondition(first() == .clarify)
        r.behind = 3000; r.leftWing = 18
        precondition(first() == .hold)
        r.leftWing = 0; r.wear = 70
        precondition(first() == .hold)
        r.wear = 0; r.seen.10 = 7
        precondition(first() == .clarify)
        r.seen.10 = 10; r.seen.7 = 7
        precondition(first() == .clarify)
        r.seen.7 = 10; r.formula = 2
        precondition(first() == .clarify)
        // 2026 cars use the same battery scale. Overtake mode only adds detail.
        r.formula = 13
        precondition(read().charge == original.charge && !read().overtake && first() == .attack)
        r.seen.16 = 10; r.overtakeAllowed = 1
        precondition(!read().overtake)
        r.rules26 = 1
        precondition(first() == .attack && read().compatible(with:original))
        precondition(read().choices(for:.battle)[0].reason.hasSuffix("Overtake mode available."))
        r.seen.16 = 7
        precondition(!read().overtake)
        r.pos = 24
        precondition(RaceSituation.read(r,at:10,goal:.automatic) != nil)
        r.pos = 6; r.rules26 = 0
        r.formula = 0; r.caution = 1
        precondition(first() == .hold)
        // In the wet a pass needs more battery and more room behind.
        r.caution = 0; r.rain = 1
        precondition(first() == .attack)
        r.behind = 2400
        precondition(first() == .defend)
        r.behind = 3000; r.energy = 2_400_000
        precondition(first() == .recharge)
        r.energy = 3_100_000
        var soaked = read()
        soaked.weather = RainCall(.intermediates,.box,"Box this lap for inters.","")
        precondition(soaked.choices(for:.battle)[0].move == .box && soaked.choices(for:.stop)[0].move == .box)
        soaked.weather = RainCall(.early,.stayOut,"Stay out for now.","")
        precondition(soaked.choices(for:.battle)[0].move == .hold)
        soaked.weather = RainCall(.right,.stayOut,"Stay out. Right tires.","")
        precondition(soaked.choices(for:.battle)[0].move == .attack && soaked.choices(for:.stop)[0].move == .stayOut)
        r.rain = 0; r.ideal = 4
        precondition(first() == .plan)
        r.ideal = 0
        precondition(read().choices(for:.stop)[0].call == "No pit window right now.")
        precondition(RaceSituation.read(r,at:13,goal:.automatic) == nil)
        r.paused = 1
        precondition(RaceSituation.read(r,at:10,goal:.automatic) == nil)
        r.paused = 0; r.uid = 103
        precondition(!original.compatible(with:read()))

        var request = StrategyRequest(initial: original,topic:.battle,started:10)
        request.selection = 1
        precondition(request.result(at:11,current:original)?.advice.move == .hold)
        precondition(request.result(at:11,current:original)?.usedAI == true)
        precondition(request.result(at:11,current:nil) == nil)
        precondition(request.result(at:11,current:read()) == nil)
        precondition(request.result(at:17,current:original) == nil)
        var changed = original
        changed.ahead = 1550
        precondition(request.result(at:11,current:changed) == nil)
        changed = original
        changed.charge = 40
        precondition(request.result(at:11,current:changed) == nil)
        request.selection = 9
        precondition(request.result(at:11,current:original)?.usedAI == false)
        precondition(request.result(at:11,current:original)?.advice.move == .attack)

        var watch = TacticalWatch()
        for n in 0..<40 {
            precondition(watch.observe(original,at:Double(n)/10,clear:n < 30) == nil)
        }
        precondition(watch.observe(original,at:4,clear:true)?.move == .attack)
        for n in 41...500 { precondition(watch.observe(original,at:Double(n)/10,clear:true) == nil) }
        watch = TacticalWatch()
        watch.acknowledged(at:0)
        for n in 0..<100 { precondition(watch.observe(original,at:Double(n)/10,clear:true) == nil) }
        var narrow = original
        narrow.ahead = 980; narrow.behind = 950; narrow.charge = 50; narrow.wear = 63
        precondition(narrow.choices(for:.battle).map(\.move) == [.defend])
        precondition(request.result(at:11,current:narrow) == nil)
        if CommandLine.arguments.contains("--model") {
            if Strategist.available {
                var marginal = original
                marginal.ahead = 980
                marginal.behind = 1850
                marginal.charge = 50
                marginal.wear = 63
                for sample in [original,marginal] {
                    let question = "Should we attack now or hold position?"
                    let start = ProcessInfo.processInfo.systemUptime
                    let index = await Strategist.select(sample,topic:.battle,question:question)
                    guard let index, sample.choices(for:.battle).indices.contains(index) else {
                        fatalError("Model returned no eligible choice.")
                    }
                    let seconds = ProcessInfo.processInfo.systemUptime - start
                    print("Synthetic Mac model test", question, sample.choices(for:.battle)[index].move, seconds)
                }
            } else { print("Model unavailable. Skipping model test.") }
        }
        print("Strategy tests passed — freshness, position, objectives, risks, pit plans and timing.")
    }
}
