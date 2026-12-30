import Foundation

@main struct SpotterTests {
    typealias Spot = (along: Double, across: Double, closing: Double)

    static func race(_ time: Double, _ cars: [Spot]) -> Race {
        var r = Race()
        r.uid = 5; r.race = 1; r.active = 1; r.player = 0; r.pos = 6; r.lap = 3; r.rolling = 70
        r.seen.0 = time; r.seen.1 = time; r.seen.2 = time
        withUnsafeMutableBytes(of:&r.near) { raw in
            let near = raw.bindMemory(to:Near.self)
            for (i,c) in cars.enumerated() {
                near[i+1] = Near(along:Float(c.along),across:Float(c.across),closing:Float(c.closing),usable:1)
            }
        }
        withUnsafeMutableBytes(of:&r.field) { raw in
            let field = raw.bindMemory(to:Car.self)
            for i in 0...cars.count { field[i].active = 1 }
        }
        return r
    }

    // Runs at the game's 20 packets a second and notes when each call comes.
    static func calls(_ seconds: Double, busy: (Double) -> Bool = { _ in false },
                      change: (inout Race, Double) -> Void = { _,_ in }, _ cars: (Double) -> [Spot]) -> [String] {
        var spotter = Spotter(), heard = [String]()
        for tick in 0...Int(seconds*20) {
            let into = Double(tick)/20
            var r = race(100+into,cars(into))
            change(&r,into)
            if let call = spotter.observe(r,busy:busy(into),at:100+into) {
                heard.append(String(format:"%.1f ",into)+call.rawValue)
            }
        }
        return heard
    }
    static func expect(_ heard: [String], _ wanted: [String], line: UInt = #line) {
        precondition(heard == wanted,"\(heard)",line:line)
    }

    static func main() {
        // A pass at 5 m/s. Called just before the overlap, cleared once the gap is safe.
        let pass: (Double) -> [Spot] = { [(12-5*$0,-2.5,-5)] }
        expect(calls(6,pass),["1.1 Car left.","4.0 Clear."])
        expect(calls(6) { [(-12+5*$0,2.5,5)] },["1.1 Car right.","4.0 Clear."])
        // Following closely, or far across the track, is not alongside.
        expect(calls(3) { _ in [(-6.8,2,0)] },[])
        expect(calls(3) { _ in [(-5,0.4,0)] },[])
        expect(calls(3) { _ in [(0,9,0)] },[])
        // A stopped car is gone before the words are.
        expect(calls(3) { [(60-60*$0,3,-60)] },[])
        // One stray packet from an online car means nothing.
        expect(calls(2) { $0 == 1 ? [(0,2,0)] : [] },[])

        // Three wide, then one drops back.
        expect(calls(4) { t in [(t < 3 ? 0 : 20,-2.5,0)] + (t >= 1 && t < 2 ? [(0,2.5,0)] : []) },
               ["0.1 Car left.","1.1 Both sides.","2.4 Still left.","3.4 Clear."])
        expect(calls(11) { _ in [(1,2.5,0)] },["0.1 Car right.","5.0 Still right.","10.1 Still right."])
        // Hovering at the edge doesn't make it chatter.
        expect(calls(4) { [(5.6+0.5*sin($0*9),2.5,0)] }.map { String($0.dropFirst(4)) },["Car right."])

        expect(calls(8) { [(1,7+0.4*sin($0*3),0)] },["1.1 Car right.","6.1 Still right."])
        // Closing hard, then settling just behind, is one call and not a false clear.
        expect(calls(4) { [($0 < 0.2 ? -9+10*$0 : -7,-2.5,$0 < 0.2 ? 10 : 0)] },["0.1 Car left."])

        // A new car cuts in. Old news waits for the engineer, and is dropped if that takes too long.
        expect(calls(6,busy:{ $0 < 4.5 },pass),["1.1 Car left.","4.5 Clear."])
        expect(calls(9,busy:{ $0 < 7 },pass),["1.1 Car left."])

        // Silent whenever racing side by side isn't the point.
        let beside: (Double) -> [Spot] = { _ in [(0,2.5,0)] }
        let quiet: [(inout Race) -> Void] = [
            { $0.caution = 1 }, { $0.caution = 3 }, { $0.pit = 1 }, { $0.paused = 1 }, { $0.red = 1 }, { $0.race = 0 },
            { $0.active = 0 }, { $0.rolling = 0 }, { $0.seen.2 = 0 },
            { r in withUnsafeMutableBytes(of:&r.field) { $0.bindMemory(to:Car.self)[1].pit = 1 } },
            { r in withUnsafeMutableBytes(of:&r.field) { $0.bindMemory(to:Car.self)[1].active = 0 } }
        ]
        for rule in quiet { expect(calls(2,change:{ r,_ in rule(&r) },beside),[]) }

        // The picture clears if the game stops sending it.
        var spotter = Spotter()
        for t in [100,100.05] { _ = spotter.observe(race(t,[(0,2.5,0)]),busy:false,at:t) }
        precondition(spotter.side == .right && spotter.near)
        spotter.expire(at:100.3)
        precondition(spotter.side == .right)
        spotter.expire(at:100.6)
        precondition(spotter.side == .none && !spotter.near)

        demos()
        print("Spotter checks passed — sides, timing, three wide, traffic, busy radio and both demos.")
    }

    // Both demos through the real decoder.
    static func demos() {
        for (ticks,packet,wanted) in [
            (360,demoPacket,["Car right.","Clear."]), (580,strategyPacket,["Car left.","Clear."])
        ] as [(Int,(Int32,Int32,UnsafeMutablePointer<UInt8>?,Int32) -> Int32,[String])] {
            var r = Race(), spotter = Spotter(), heard = [String](), bytes = [UInt8](repeating:0,count:1460)
            for tick in 0..<ticks {
                let time = 1+Double(tick)/10
                for id: Int32 in [1,6,7,10,2,0] {
                    let n = packet(Int32(tick),id,&bytes,1460)
                    precondition(feed(&r,&bytes,n,time) > 0)
                }
                if let call = spotter.observe(r,busy:false,at:time) { heard.append(call.rawValue) }
            }
            precondition(heard == wanted,"\(heard)")
        }
    }
}
