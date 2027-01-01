import Foundation

private func feedAll(_ demo: TrialDemo, _ coach: inout LapCoach, session: UInt8 = 97, drop: (Int,UInt8) -> Bool = { _,_ in false },
                     quiet: Bool = false, change: (Int,inout Data) -> Void = { _,_ in }) -> [(lap: Int32, distance: Float, line: String)] {
    var race = Race(), said = [(lap: Int32, distance: Float, line: String)](), silentUntil = 0.0
    for i in 0..<demo.count {
        let time = 10+Double(i)/Double(TrialDemo.rate)
        for raw in demo.packets(i) {
            var data = raw
            data[7] = session
            change(i,&data)
            if drop(i,data[6]) { continue }
            let event = data.withUnsafeBytes { feed(&race,$0.bindMemory(to:UInt8.self).baseAddress,Int32(data.count),time) }
            precondition(event > 0,"packet \(data[6]) refused")
            _ = coach.observe(race,packet:Int(data[6]),at:time)
        }
        let clear = radioClear(&race,time) != 0 && time >= silentUntil
        if let line = coach.next(clear:clear,quiet:quiet) {
            said.append((race.lap,race.lapDistance,line))
            silentUntil = time+LapCoach.seconds(line)
        }
    }
    return said
}

@main struct CoachTests {
    static func fix(_ mistake: TrialDemo.Mistake, at corner: Int = 2) -> Fix? {
        var coach = LapCoach()
        _ = feedAll(TrialDemo([[:],[corner:mistake]],tail:100),&coach)
        precondition(coach.log.laps.count == 2 && coach.log.corners.count == 4)
        return coach.log.losses(coach.log.laps[1].id)[corner].fix
    }

    static func main() throws {
        setvbuf(stdout,nil,_IONBF,0)
        // The demo goes through the live decoder.
        let demo = TrialDemo()
        var coach = LapCoach()
        let said = feedAll(demo,&coach)
        for s in said { print("  L\(s.lap) \(Int(s.distance)) m: \(s.line)") }
        print("  Laps \(demo.lapTimes), ideal \(coach.log.ideal ?? 0), frames \(demo.count)")
        let log = coach.log
        precondition(log.laps.map(\.milliseconds) == demo.lapTimes)
        precondition(log.corners.map(\.name) == ["Slow right","Medium left","Slow right","Slow right"],"\(log.corners.map(\.name))")
        precondition(log.corners.map(\.sector) == [1,2,2,3])
        for (corner,apex) in zip(log.corners,[470,800,1190,1720] as [Float]) { precondition(abs(corner.apex-apex) < 60) }
        precondition(log.record?.milliseconds == demo.lapTimes.min() && log.record?.trace.hasMap == true)
        // The corners cover the whole lap, so their times add up to it.
        for lap in log.laps { precondition(abs(log.passes[lap.id]!.reduce(0) { $0+$1.time }-lap.milliseconds) <= 4) }
        precondition(log.ideal! <= log.record!.milliseconds)
        precondition(log.losses(log.laps[1].id).max { $0.milliseconds < $1.milliseconds }?.fix == .frontLock)
        precondition(said.contains { $0.lap == 2 && $0.line.contains("benchmark") })
        precondition(said.contains { $0.lap == 3 && $0.line.contains("Slow right in sector 2") || $0.line.contains("slow right in sector 2") })
        precondition(said.contains { $0.lap == 3 && $0.line == "Next corner. Softer on the brakes." && $0.distance > 800 && $0.distance < 1150 })
        precondition(said.contains { $0.lap == 3 && $0.line.hasPrefix("Better.") })
        precondition(said.contains { $0.lap == 4 && $0.line.hasPrefix("New best by") })

        // Each mistake gets its own advice.
        precondition(fix(.init()) == nil)
        precondition(fix(.init(lock:true)) == nil) // A lockup that cost nothing.
        precondition(fix(.init(slow:12,lock:true)) == .frontLock)
        precondition(fix(.init(late:30,spin:true)) == .spin)
        precondition(fix(.init(late:30,slide:true)) == .exitOversteer)
        precondition(fix(.init(late:40)) == .power(40),"\(String(describing:fix(.init(late:40))))")
        if case .brakeLater(let m)? = fix(.init(early:25)) { precondition((15...35).contains(m)) } else { preconditionFailure() }
        precondition(fix(.init(slow:12,wide:true)) != nil)

        // Quiet mode, a cut, lost packets and a restart.
        coach = LapCoach()
        precondition(feedAll(demo,&coach,quiet:true).isEmpty && coach.log.laps.count == 3)
        coach = LapCoach()
        var lap = 0
        let cut = feedAll(demo,&coach,change:{ _,p in
            guard p[6] == 2 else { return }
            lap = Int(p[62])
            let d = p.subdata(in:49..<53).withUnsafeBytes { $0.loadUnaligned(as:Float.self) }
            if lap == 3 && d > 1200 { p[66] = 1 }
        })
        precondition(coach.log.laps[2].valid == false && coach.log.record?.milliseconds == demo.lapTimes[0])
        precondition(coach.log.passes[coach.log.laps[2].id]!.map(\.cut) == [false,false,true,false])
        precondition(cut.contains { $0.lap == 4 && $0.line.hasPrefix("Lap invalid.") })
        coach = LapCoach()
        let first = demo.count/6
        _ = feedAll(demo,&coach,drop:{ i,_ in i > first && i < first+60 })
        precondition(coach.log.laps.count == 2,"a lap with a hole is not analyzed")
        coach = LapCoach()
        _ = feedAll(demo,&coach,drop:{ _,id in id == 13 || id == 0 }) // An older recording without the new packets.
        precondition(coach.log.laps.count == 3 && coach.log.record?.trace.hasMap == false)

        // Later corners of an invalid lap can't become a best.
        coach = LapCoach()
        _ = feedAll(demo,&coach,change:{ _,p in
            if p[6] == 2, p[62] == 3 { p[66] = 1 }
        })
        precondition(coach.log.ideal! >= demo.lapTimes[0]-1500 && coach.log.bests.allSatisfy(\.proven))

        // The last corner's gain is said over the line, since no road is left before it.
        let lastBad = TrialDemo([[:],[3:.init(slow:15,late:20,lock:true)],[:]],tail:380)
        coach = LapCoach()
        let last = feedAll(lastBad,&coach)
        precondition(last.contains { $0.line.contains("better.") || $0.line.hasPrefix("Better.") },"\(last)")

        // One lap is a benchmark, not a verdict.
        coach = LapCoach()
        _ = feedAll(TrialDemo([[:]],tail:300),&coach)
        precondition(coach.board.call.headline == "Benchmark set")

        // The same mistake every lap: never claim the lap was clean, even after moving on.
        let stuck = TrialDemo([[:]]+Array(repeating:[2:.init(slow:13,late:28,lock:true)],count:6),tail:380)
        coach = LapCoach()
        _ = feedAll(stuck,&coach)
        precondition(coach.answer(.focus).hasPrefix("Slow right in sector 2"),coach.answer(.focus))
        precondition(!coach.board.call.reason.hasPrefix("No corner"))

        // Best corners outlive the laps they came from.
        let many = TrialDemo([[2:.init(slow:10)],[0:.init(slow:10),1:.init(slow:20)]]+Array(repeating:[0:.init(slow:10),2:.init(slow:10)],count:14),tail:100)
        coach = LapCoach()
        _ = feedAll(many,&coach)
        precondition(coach.log.laps.count == 12 && coach.log.kept.count <= 6)
        precondition(coach.log.ideal! < many.lapTimes.min()!-100)

        // Packets of a frame can arrive in any order, and other modes are left alone.
        coach = LapCoach()
        _ = feedAll(demo,&coach,change:{ _,p in if p[6] == 1 { p[35] = 15 } })
        precondition(!coach.active && coach.log.laps.isEmpty)

        // A new session on the same track races the saved best.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        LapCoach.save(log,to:folder)
        precondition(LapCoach.latest(in:folder) == log)
        let bytes = try Data(contentsOf:folder.appendingPathComponent(log.key+".json")).count
        print("  Saved session: \(bytes/1024) KB")
        coach = LapCoach(folder:folder)
        _ = feedAll(TrialDemo([[2:.init(slow:13,late:28,lock:true)]],tail:300),&coach,session:98)
        precondition(coach.log.laps.count == 1 && coach.log.record?.milliseconds == demo.lapTimes.min())
        precondition(coach.log.losses(coach.log.laps[0].id)[2].fix == .frontLock)
        // Leaving the app and coming back to the same session keeps its laps.
        LapCoach.save(coach.log,to:folder)
        coach = LapCoach(folder:folder)
        _ = feedAll(TrialDemo([[:]],tail:300),&coach,session:98)
        precondition(coach.log.laps.count == 2)
        precondition(LapCoach.words(212) == "2 tenths" && LapCoach.words(60) == "6 hundredths" && LapCoach.words(1240) == "1.2 seconds")
        precondition(LapCoach.clock(81_432) == "1 minute 21.4" && LapCoach.short(61_005) == "1:01.005")
        print("Lap coach passed — corners, lost time, one fix, timing of tips, cuts, gaps and saved laps.")
    }
}
