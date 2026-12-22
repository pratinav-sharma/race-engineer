import Foundation

@main struct StrategyTests {
    static func main() async {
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
        r.formula = 0; r.caution = 1
        precondition(first() == .hold)
        r.caution = 0; r.rain = 1
        precondition(first() == .hold)
        r.rain = 0; r.ideal = 4
        precondition(first() == .plan)
        r.ideal = 0
        precondition(read().choices(for:.stop)[0].move == .clarify)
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
