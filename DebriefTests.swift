import Foundation

@main struct DebriefTests {
    static func main() throws {
        var r = Race()
        r.uid = 135
        r.active = 1
        r.race = 1
        r.resultStatus = 2
        r.total = 20
        r.compound = 17
        var report = Debrief()
        var time = 1.0
        func lap(_ n: Int32, _ pos: Int32, _ ms: UInt32 = 90_000, packet: Int = 2, event: Int32 = 1) {
            time += 0.1
            r.seen.1 = time
            r.seen.2 = time
            r.seen.7 = time
            r.lap = n; r.pos = pos; r.lastMS = ms
            report.observe(r,packet:packet,event:event,at:time)
        }
        r.caution = 3
        lap(1,16)
        r.caution = 0
        lap(1,15)
        precondition(!report.hasData)
        lap(2,12)
        precondition(report.hasData && !report.finished)
        precondition(report.laps[0].gain == 3 && report.laps[0].partial)
        lap(3,13,89_000)
        lap(4,13,87_500)
        lap(5,10,88_200)
        precondition(report.laps[1].gain == -1)
        precondition(report.delta(for:report.laps[1]) == 1500)
        precondition(report.previousDelta(for:report.laps[2]) == -1500)
        precondition(report.previousDelta(for:report.laps[3]) == 700)
        precondition(report.delta(for:report.laps[0]) == nil)
        r.caution = 1
        lap(5,10,packet:1,event:Int32(FULL_SC))
        r.caution = 0
        lap(6,10,84_000)
        r.pit = 1
        lap(6,10)
        lap(7,15)
        r.pit = 0
        lap(8,15)
        lap(8,15,packet:10,event:Int32(WING))
        lap(8,15,event:Int32(TIME_PENALTY))
        lap(9,15)
        r.invalidLap = 1
        lap(9,15)
        r.invalidLap = 0
        lap(10,15)
        precondition(report.laps[4].caution && report.laps[5].pit && report.laps[6].pit)
        precondition(report.laps[7].wing && report.laps[7].penalty && report.laps[8].invalid)
        precondition(report.laps.suffix(5).allSatisfy { !$0.comparable })
        r.compound = 16
        lap(10,15,packet:7)
        lap(11,15)
        lap(12,15,83_000)
        precondition(report.delta(for:report.laps[1]) == 1500)
        precondition(report.delta(for:report.laps[10]) == 0)
        r.rain = 1
        lap(12,15,packet:1)
        lap(13,15)
        lap(14,15,95_000)
        precondition(report.delta(for:report.laps[12]) == 0)
        precondition(report.delta(for:report.laps[11]) == nil)

        // Neither skipped laps nor gaps in the stream yield invented results.
        lap(16,12)
        lap(17,12,UInt32.max)
        precondition(report.laps.last?.partial == true && report.laps.last?.milliseconds == nil)
        precondition(!report.laps.contains { $0.number == 14 || $0.number == 15 })
        time += 4
        lap(18,12)
        precondition(report.laps.last?.number == 16)
        lap(19,10)
        precondition(report.laps.last?.number == 18 && report.laps.last?.partial == true)

        // Rewind removes later laps, including incidents, and recomputes rankings.
        lap(19,10,packet:3,event:Int32(CANCEL_CALL))
        lap(3,14,89_000)
        precondition(report.laps.map(\.number) == [1,2])
        precondition(report.delta(for:report.laps[1]) == 0)
        lap(4,12)
        lap(4,12,packet:3,event:Int32(CANCEL_CALL))
        lap(4,12)
        lap(5,10)
        precondition(report.laps.last?.partial == true)
        r.resultStatus = 3; r.active = 0
        lap(5,9,88_800)
        precondition(report.finished && report.title == "Finished · P9")
        precondition(report.laps.last?.milliseconds == nil && report.laps.last?.gain == 1)
        precondition(!report.highlights.isEmpty)
        let completed = report
        lap(6,9,88_800)
        precondition(report == completed)
        let data = try JSONEncoder().encode(completed)
        let restored = try JSONDecoder().decode(Debrief.self,from:data)
        precondition(restored == completed)
        let suite = "ApexTest." + UUID().uuidString
        let store = UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        completed.saveLatest(to:store)
        precondition(Debrief.loadLatest(from:store) == completed)
        Debrief().saveLatest(to:store)
        precondition(!Debrief.loadLatest(from:store).hasData)

        r.uid = 136; r.active = 1; r.resultStatus = 2
        lap(2,5)
        precondition(!report.finished && !report.hasData)
        lap(3,6)
        r.player = 2
        lap(3,8)
        precondition(!report.hasData)
        r.resultStatus = 7; r.active = 0
        lap(3,8)
        precondition(report.finished && report.laps.isEmpty && report.title == "Retired")
        r.uid = 137; r.active = 1; r.resultStatus = 2
        lap(20,9)
        r.resultStatus = 3; r.active = 0
        lap(21,8,88_700)
        precondition(report.finished && report.laps.count == 1 && report.laps.first?.milliseconds == 88_700)
        print("Debrief passed — position, pace groups, incidents, gaps, rewinds, finish and JSON.")
    }
}
