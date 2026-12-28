import Foundation

@main struct PassTests {
    static func main() throws {
        var time = 1.0
        // Drives completed laps of one session through the real debrief.
        func drive(_ uid: UInt64, laps: Int32, of total: Int32, race: Int32 = 1) -> Debrief {
            var r = Race()
            r.uid = uid; r.active = 1; r.race = race; r.resultStatus = 2; r.total = total; r.compound = 17; r.pos = 5
            var report = Debrief()
            for lap in 1...laps+1 {
                time += 0.1
                r.seen.1 = time; r.seen.2 = time; r.seen.7 = time
                r.lap = lap; r.lastMS = 90_000
                report.observe(r,packet:2,event:1,at:time)
            }
            return report
        }

        var free = FreeRaces()
        precondition(free.left == 3 && free.covers(1))
        let early = free.count(drive(1,laps:4,of:10),of:10)
        precondition(!early && free.left == 3)
        let half = free.count(drive(1,laps:5,of:10),of:10)
        precondition(half && free.left == 2)
        // The rest of the race, and coming back to it, cost nothing more.
        let again = free.count(drive(1,laps:9,of:10),of:10)
        precondition(!again && free.left == 2)
        // Practice and qualifying never reach the debrief.
        let practice = free.count(drive(2,laps:9,of:10,race:0),of:10)
        precondition(!practice && free.left == 2)
        // An odd distance needs the lap after the middle.
        let short = free.count(drive(3,laps:2,of:5),of:5)
        let enough = free.count(drive(3,laps:3,of:5),of:5)
        precondition(!short && enough && free.left == 1)
        let unknown = free.count(drive(4,laps:3,of:5),of:0)
        precondition(!unknown && free.covers(4))
        let last = free.count(drive(4,laps:3,of:5),of:5)
        precondition(last && free.left == 0)
        // The last free race runs to its end. The next one needs the pass.
        precondition(free.covers(4) && !free.covers(5) && !free.covers(0))
        let extra = free.count(drive(5,laps:5,of:5),of:5)
        precondition(!extra && free.sessions == [1,3,4])

        // Session numbers use all 64 bits.
        var large = FreeRaces()
        _ = large.count(drive(.max,laps:3,of:5),of:5)
        let copy = try JSONDecoder().decode(FreeRaces.self,from:JSONEncoder().encode(large))
        precondition(copy == large && copy.sessions == [.max])

        precondition(PassPrices(yearly:"",monthly:"",yearlyCost:Decimal(string:"19.99")!,monthlyCost:Decimal(string:"2.99")!).saving == 44)
        precondition(PassPrices(yearly:"",monthly:"",yearlyCost:36,monthlyCost:3).saving == nil)
        precondition(PassPrices(yearly:"",monthly:"",yearlyCost:20,monthlyCost:0).saving == nil)
        print("Season pass tests passed.")
    }
}
