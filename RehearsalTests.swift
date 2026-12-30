import Foundation

@main struct RehearsalTests {
    static func main() {
        var r = Race(), stint = Stint(), pit = PitStrategy(), report = Debrief(), memory = Conversation(), score = CallScore()
        var bytes = [UInt8](repeating:0,count:1460)
        for tick in 0..<580 {
            let time = 1 + Double(tick)/10
            for id: Int32 in [1,6,7,10,11,2,3] {
                let n = strategyPacket(Int32(tick),id,&bytes,1460)
                if n == 0 { continue }
                let event = feed(&r,&bytes,n,time)
                precondition(event > 0)
                report.observe(r,packet:Int(id),event:event,at:time)
                stint.observe(r,packet:Int(id),event:event,at:time)
                pit.observe(r,packet:Int(id),event:event,at:time)
                score.observe(r,packet:Int(id),at:time)
            }
            // The two pit calls the app makes here. The second one is followed.
            if tick == 80 { score.called(Advice(.box,"Car behind has pitted. Box this lap for softs.",""),about:"rivalStop",race:r,at:time) }
            if tick == 180 { score.called(Advice(.box,"Planned stop this lap for softs.",""),about:"plan",race:r,at:time) }
            let forecast = stint.forecast(r,at:time)
            if tick < 180 { precondition(forecast == nil) }
            if tick == 220 {
                guard var s = RaceSituation.read(r,at:time,goal:.automatic),
                      let forecast else { fatalError("Expected lap four estimate") }
                s.forecast = forecast
                precondition(forecast.lapsLeft == 5)
                s.pitAdvice = pit.assess(r,at:time,lapsLeft:forecast.lapsLeft)
                precondition(s.choices(for:.undercut)[0].call == PitAssessment.lossQuestion)
                let prompt = PitReply(asked:time,topic:.undercut,situation:s)
                guard case .pitLoss(let seconds,false) = RadioIntent.parse("Twenty seconds",requireEngineer:false),
                      prompt.accepts(s,at:time+1) else { fatalError("Lost clarification") }
                setPitLoss(&r,Int32(seconds*1000))
            }
            if (240..<385).contains(tick) { precondition(r.trafficPosition == 8) } // The README walkthrough answers this late.
            // Beside the car we have just jumped, the race screen says to defend.
            if tick == 470 || tick == 490 {
                let move = RaceSituation.read(r,at:time,goal:.automatic)!.choices(for:.battle)[0].move
                precondition(tick == 470 ? move == .hold : move == .defend,"\(tick) \(move)")
            }
            if tick == 240 {
                var s = RaceSituation.read(r,at:time,goal:.automatic)!
                s.pitAdvice = pit.assess(r,at:time,lapsLeft:forecast?.lapsLeft)
                precondition(s.choices(for:.undercut)[0].call.contains("Consider the undercut"))
                precondition(s.choices(for:.traffic)[0].call.contains("P8"))
                memory.remember(.strategy(.undercut),state:s,move:.plan,at:time)
                guard case .follow(let question) = RadioIntent.parse("And the other one?",requireEngineer:false)
                    else { fatalError("Lost follow-up") }
                precondition(memory.reply(question,current:s,at:time) == .refresh(.strategy(.overcut)))
                precondition(s.choices(for:.overcut)[0].call.contains("No clear overcut"))
            }
        }
        precondition(report.finished && report.laps.count == 6 && report.title == "Finished · P5")
        precondition(report.laps[3].gain == -1 && report.laps[4].gain == 2 && report.laps.last?.milliseconds == nil)
        precondition(report.previousDelta(for:report.laps[2]) == 200)
        precondition(!report.highlights.isEmpty)
        precondition(Debrief.stops(in:report.laps).map(\.number) == [4])
        report.calls = score.calls
        precondition(report.engineer! == (2,1),"\(score.calls)")
        precondition(score.calls.map(\.places) == [0,2] && score.calls.map(\.followed) == [false,true])
        print("Integrated strategy demo passed — tire life, spoken pit loss, P8 projection, follow-up and P5 finish.")
    }
}
