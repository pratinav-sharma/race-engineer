import Foundation

@main struct StintTests {
    private struct Driver {
        var race = Race()
        var stint = Stint()
        var time = 1.0

        init() {
            race.uid = 11
            race.race = 1
            race.active = 1
            race.lap = 2
            race.total = 25
            race.compound = 17
            race.wearExact = (38,36,32,35)
            sample()
        }

        var estimate: TireForecast? { stint.forecast(race,at:time) }

        mutating func sample(event: Int32 = Int32(ACCEPT), delay: Double = 0.1) {
            time += delay
            race.seen.1 = time
            race.seen.2 = time
            race.seen.7 = time
            stint.observe(race,packet:2,event:event,at:time)
            race.seen.10 = time
            stint.observe(race,packet:10,event:Int32(ACCEPT),at:time)
        }

        mutating func line(_ wear: (Float,Float,Float,Float)) {
            race.lap += 1
            race.age += 1
            race.wearExact = wear
            sample(event:Int32(LAP_CALL))
        }
    }

    static func main() {
        var car = Driver()
        car.line((40,38,33,36))
        car.line((42,40,37,37))
        precondition(car.estimate == nil) // The first observation was partway through a lap.
        car.line((44,42,41,38))
        let estimate = car.estimate!
        precondition(estimate.lapsLeft == 6 && estimate.reason.contains("Front left"))
        precondition(estimate.summary.contains("6 laps") && estimate.call.contains("65 percent"))
        precondition(estimate.finishCall(remaining:6).contains("should reach"))
        precondition(estimate.finishCall(remaining:7).contains("Marginal"))
        precondition(estimate.finishCall(remaining:8).contains("before the finish"))
        let stable = car
        car.race.wearExact.2 = 43
        car.sample()
        precondition(car.estimate?.lapsLeft == 5)
        car.line((46,44,46,39))
        precondition(car.estimate?.lapsLeft == 3) // Peak rate 5, 19 points to target.
        car.line((48,46,55,40))
        precondition(car.estimate == nil) // Acceleration too large.
        car.race.wearExact.2 = 65
        car.sample()
        precondition(car.estimate?.reached == true && car.estimate?.lapsLeft == 0)

        let changes: [(inout Race) -> Void] = [
            { $0.uid += 1 }, { $0.player += 1 }, { $0.rain = 1 }, { $0.caution = 1 },
            { $0.invalidLap = 1 }, { $0.paused = 1 }, { $0.red = 1 }, { $0.pit = 1 }, { $0.stops += 1 },
            { $0.age = 0 }, { $0.compound = 16 }, { $0.lap -= 1 }, { $0.lap += 2 },
            { $0.wearExact.0 -= 2 }, { $0.wearExact.1 += 15 }, { $0.leftWing = 8 },
            { $0.wearExact.2 = .nan }, { $0.formula = 2 }, { $0.active = 0 }
        ]
        for change in changes {
            car = stable
            change(&car.race)
            car.sample()
            precondition(car.estimate == nil)
        }
        car = stable
        car.sample(event:Int32(CANCEL_CALL))
        precondition(car.estimate == nil)
        car = stable
        precondition(car.stint.forecast(car.race,at:car.time+3) == nil)
        car.sample(delay:4)
        precondition(car.estimate == nil)
        car = stable
        car.race.frame.2 = 99
        car.race.frame.10 = 98
        car.line((46,44,45,39))
        precondition(car.estimate == nil) // Damage from before the crossing arrived late.
        car.race.frame.10 = 100
        car.sample()
        precondition(car.estimate?.lapsLeft == 5)
        car = stable
        car.race.frame.2 = 99
        car.line((46,44,45,39))
        car.race.frame.10 = 101
        car.sample(delay:1.1)
        precondition(car.estimate == nil) // Too far from crossing.
        car = stable
        car.line((46,44,45,38)) // Frozen wheel.
        precondition(car.estimate == nil)
        car = Driver()
        car.line((40,38,33,36))
        car.line((41,39,34,37))
        car.line((42,40,35,38))
        precondition(car.estimate?.finishCall(remaining:14).contains("Too far") == true)
        print("Stint checks passed — complete laps, limiting wheel, finish margin, stale data, outliers and resets.")
    }
}
