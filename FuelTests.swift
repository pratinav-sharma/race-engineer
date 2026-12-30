import Foundation

@main struct FuelTests {
    // Drives whole laps with packets in the game's order, ten times a second.
    struct Drive {
        var r = Race(), watch = FuelWatch(), time = 100.0, frame: UInt32 = 0
        var tank: Double, burn: Double, spare: Double?
        var heard = [String](), quiet = false, clear = true

        init(total: Int32, tank: Double, burn: Double, dash: Double? = nil) {
            r.uid = 9; r.race = 1; r.active = 1; r.pos = 6; r.lap = 1; r.total = total; r.trackLength = 5000
            self.tank = tank; self.burn = burn; spare = dash
        }
        mutating func tick(event: Int32 = Int32(ACCEPT)) {
            time += 0.1; frame += 1
            r.seen.1 = time; r.seen.2 = time
            r.frame.2 = frame
            watch.observe(r,packet:2,event:event,at:time)
            r.seen.7 = time; r.frame.7 = frame
            r.fuelTank = Float(tank)
            r.fuel = Float(spare ?? 0)
            watch.observe(r,packet:7,event:Int32(ACCEPT),at:time)
            if let call = watch.next(r,at:time,clear:clear,quiet:quiet) { heard.append("L\(r.lap) \(call.call)") }
        }
        // Drives to the next line. Changes apply for the middle of the lap.
        mutating func lap(_ change: ((inout Drive) -> Void)? = nil, back: ((inout Drive) -> Void)? = nil) {
            for i in 0..<20 {
                if i == 5 { change?(&self) }
                if i == 15 { back?(&self) }
                tick()
                tank -= burn/20
            }
            r.lap += 1
            tick()
        }
        mutating func laps(_ n: Int) { for _ in 0..<n { lap() } }
        var answer: Advice? { watch.advice(r,at:time) }
    }
    static func expect(_ d: Drive, _ calls: [String], line: UInt = #line) {
        precondition(d.heard == calls,"line \(line): \(d.heard)")
    }

    static func main() {
        // Half a lap short over 20. One warning, a reminder, then on target, and off again when it's safe.
        var d = Drive(total:20,tank:31.2,burn:1.6,dash:-0.6)
        d.lap()
        precondition(d.answer?.call == "Fuel is half a lap short. Lift and coast.") // The game's figure.
        precondition(d.answer!.reason.contains("game's figure"))
        d.laps(1)
        expect(d,["L3 Fuel is half a lap short. Lift and coast."])
        precondition(d.answer?.move == .fuel && d.watch.low(d.r,at:d.time))
        precondition(d.answer!.reason == "Burning 1.60 kilos a lap. Target 1.56 over 18 laps.")
        d.laps(3)
        precondition(d.heard.last == "L6 Still half a lap short on fuel. Lift earlier.","\(d.heard)")
        d.burn = 1.45
        d.laps(2)
        precondition(d.heard.last == "L7 Fuel is on target. Keep lifting.","\(d.heard)")
        precondition(d.answer?.call == "Fuel is on target. Keep lifting." && !d.watch.low(d.r,at:d.time))
        d.laps(6)
        precondition(d.heard.last == "L13 Fuel is good now. No more lifting.","\(d.heard)")
        precondition(d.heard.count == 4 && !d.watch.saving)

        // Plenty of fuel is said once, near the end.
        d = Drive(total:12,tank:21,burn:1.6,dash:1)
        d.laps(5)
        precondition(d.answer?.call == "Fuel is good. About one lap spare.")
        expect(d,[])
        d.laps(6)
        expect(d,["L7 Fuel is good to the end. No need to lift."])
        d = Drive(total:12,tank:21,burn:1.6,dash:1)
        d.quiet = true
        d.laps(11)
        expect(d,[])

        // A short race still gets its warning, and quiet mode keeps it.
        d = Drive(total:5,tank:7.5,burn:1.6,dash:-0.3)
        d.quiet = true
        d.laps(4)
        precondition(d.heard.first == "L3 Fuel is a quarter of a lap short. Lift and coast.","\(d.heard)")
        // The game disagrees, so wait for three laps.
        d = Drive(total:20,tank:30.4,burn:1.6,dash:0.4)
        d.laps(5)
        expect(d,["L5 Fuel is one lap short. Lift and coast."])
        precondition(d.answer!.reason.hasSuffix("The game's figure assumes a lower burn."))
        // Early estimates inside the noise are tight, not short.
        d = Drive(total:50,tank:79.5,burn:1.6,dash:0)
        d.laps(6)
        expect(d,[])
        precondition(d.answer?.call == "Fuel is tight. Lift where it's free.")

        // Safety car, pit and flashback laps never reach the burn rate.
        d = Drive(total:20,tank:33,burn:1.6,dash:0.6)
        d.laps(4)
        d.lap({ $0.r.caution = 1; $0.burn = 0.6 },back:{ $0.r.caution = 0; $0.burn = 1.6 })
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"),d.answer!.reason)
        d.lap({ $0.r.pit = 1; $0.burn = 4 },back:{ $0.r.pit = 0; $0.burn = 1.6 })
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"))
        d.lap({ $0.tank += 1 }) // Rewound within the lap.
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"))
        d.r.lap -= 1; d.tank += 1.6
        d.tick(event:Int32(CANCEL_CALL))
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"))
        d.laps(2)
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"))

        // Rain burns differently, so dry laps stop counting.
        d.r.rain = 1; d.burn = 1.2
        d.lap()
        precondition(d.answer!.reason.contains("game's figure"))
        d.laps(2)
        precondition(d.answer!.reason.hasPrefix("Burning 1.20"),d.answer!.reason)

        // No calls under caution, in the pits, or while the radio is busy.
        for key in [\Race.caution, \.pit, \.paused, \.red] {
            d = Drive(total:20,tank:29,burn:1.6,dash:-1)
            d.clear = false
            d.laps(3)
            d.clear = true
            d.r[keyPath:key] = 1
            d.tick()
            expect(d,[])
            d.r[keyPath:key] = 0
            d.tick()
            precondition(d.heard.count == 1)
        }

        // A figure that counts the whole tank is read as such.
        d = Drive(total:20,tank:32.8,burn:1.6,dash:19)
        d.lap()
        precondition(d.answer == nil)
        for _ in 0..<4 { d.spare = d.tank/1.6; d.lap() }
        expect(d,[])
        precondition(d.answer!.call == "Fuel is good. About half a lap spare.",d.answer!.call)

        // A lapped car needs one lap less.
        d = Drive(total:20,tank:31.2,burn:1.6,dash:-0.6)
        withUnsafeMutableBytes(of:&d.r.field) { raw in
            let cars = raw.bindMemory(to:Car.self)
            cars[0].active = 1; cars[0].position = 6; cars[0].distance = 5000
            cars[1].active = 1; cars[1].position = 1; cars[1].distance = 11000
        }
        d.laps(6)
        expect(d,[])

        // The leader takes the flag first. The lap they save us must not come back.
        withUnsafeMutableBytes(of:&d.r.field) { raw in raw.bindMemory(to:Car.self)[1].active = 0 }
        d.laps(8)
        expect(d,[])
        // A broken distance from the network is ignored.
        for bad in [Float.infinity, .nan, 1e30] {
            withUnsafeMutableBytes(of:&d.r.field) { raw in
                let cars = raw.bindMemory(to:Car.self)
                cars[1].active = 1; cars[1].distance = bad
            }
            d.tick()
        }

        // Joining halfway round a lap, or losing the signal over the line, measures nothing false.
        d = Drive(total:20,tank:24,burn:1.6,dash:-0.5)
        d.r.lap = 5
        d.burn = 0.8
        d.lap()
        precondition(d.answer!.reason.contains("game's figure"))
        d.burn = 1.6
        d.lap()
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"),d.answer!.reason)
        d = Drive(total:20,tank:33,burn:1.6,dash:0.6)
        d.laps(5)
        d.time += 5; d.tank -= 2.4; d.r.lap += 1
        d.tick()
        precondition(d.answer!.reason.contains("game's figure"))
        d.laps(2)
        precondition(d.answer!.reason.hasPrefix("Burning 1.60"),d.answer!.reason)

        // Close to zero, the game's figure is no reason to lift.
        d = Drive(total:20,tank:33,burn:1.6,dash:-0.02)
        d.tick()
        precondition(d.answer?.call == "Fuel is just enough." && !d.watch.low(d.r,at:d.time))

        // Late in the race, a driver who responds at once isn't nagged for the lap before.
        d = Drive(total:10,tank:15.6,burn:1.6,dash:0.5)
        d.clear = false
        d.laps(7)
        d.clear = true
        d.burn = 1.45
        d.laps(2)
        precondition(d.heard == ["L8 Fuel is a quarter of a lap short. Lift and coast.",
                                 "L9 Fuel is on target. Keep lifting."],"\(d.heard)")

        // Saving asked for in the wet says nothing about dry pace.
        d = Drive(total:20,tank:25,burn:1.3,dash:-1)
        d.r.rain = 1
        d.laps(3)
        precondition(d.watch.saving)
        d.r.rain = 0; d.burn = 1.5
        d.laps(1)
        precondition(!d.watch.saving && !d.heard.contains { $0.contains("good now") })

        // Fuel use turned off, stale data, and a new session.
        d = Drive(total:20,tank:10,burn:0,dash:0)
        d.laps(4)
        expect(d,[])
        precondition(d.answer!.call == "Fuel isn't burning in this session.")
        precondition(d.watch.advice(d.r,at:d.time+4) == nil)
        d = Drive(total:20,tank:29,burn:1.6,dash:-1)
        d.laps(4)
        d.r.uid = 10
        d.tick()
        precondition(!d.watch.saving && d.answer!.reason.contains("game's figure"))
        precondition([0.1,0.5,0.7,1,1.5,2.6].map(FuelWatch.amount) ==
                     ["a quarter of a lap","half a lap","three quarters of a lap","one lap","one and a half laps","3 laps"])

        // The strategy demo through the real decoder has enough fuel and says so when asked.
        var live = Race(), watch = FuelWatch(), bytes = [UInt8](repeating:0,count:1460)
        for tick in 0..<580 {
            let time = 1+Double(tick)/10
            for id: Int32 in [1,6,7,10,12,2] {
                let n = strategyPacket(Int32(tick),id,&bytes,1460)
                let event = feed(&live,&bytes,n,time)
                watch.observe(live,packet:Int(id),event:event,at:time)
            }
            precondition(watch.next(live,at:time,clear:true,quiet:false) == nil)
            if tick == 240 {
                var s = RaceSituation.read(live,at:time,goal:.automatic)!
                precondition(s.choices(for:.fuel)[0].call == "No fuel reading yet.")
                s.fuel = watch.advice(live,at:time)
                precondition(s.choices(for:.fuel)[0].call == "Fuel is good. About three quarters of a lap spare.",s.fuel!.call)
            }
        }
        print("Fuel checks passed — burn, warnings, saving, cautions, pits, flashbacks, rain, lapped cars and demo.")
    }
}
