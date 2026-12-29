import Foundation

// 65% is Apex's existing wear planning point. It does not predict a puncture.
struct TireForecast: Equatable {
    let lapsLeft: Int
    let reason: String
    let reached: Bool

    private var distance: String {
        if lapsLeft == 0 { return "Under one lap" }
        if lapsLeft > 10 { return "Over ten laps" }
        return "About \(lapsLeft) lap\(lapsLeft == 1 ? "" : "s")"
    }

    var summary: String { reached ? "65% wear reached" : "\(distance) to 65% wear" }
    var call: String { reached ? "At the wear target. Check the pit plan." : "\(distance) to 65 percent wear." }

    // With no reliable fraction of the current lap, a one-lap margin is ambiguous.
    func finishCall(remaining: Int) -> String {
        guard remaining > 0 else { return "Check the race distance." }
        if reached { return call }
        if remaining > 10 && lapsLeft > 10 { return "Too far out to judge the finish." }
        if lapsLeft >= remaining { return "On current wear, the tires should reach the finish." }
        if lapsLeft == remaining-1 { return "Marginal to the finish. Watch tire wear." }
        return "Likely past 65 percent before the finish. Check the pit plan."
    }
}

struct Stint {
    private struct SetID: Equatable {
        let session: UInt64
        let driver, stops, compound, leftWing, rightWing: Int32
        init(_ r: Race) {
            session = r.uid
            driver = r.player
            stops = r.stops
            compound = r.compound
            leftWing = r.leftWing
            rightWing = r.rightWing
        }
    }

    private var set: SetID?
    private var age: Int32 = 0
    private var lap: Int32 = 0
    private var lastPacket = 0.0
    private var crossing: (time: Double, frame: UInt32)?
    private var previousWear: [Double] = []
    private var samples: [[Double]] = []

    private func usable(_ state: Race, at time: Double) -> Bool {
        var r = state
        return r.race != 0 && modernF1(&r) != 0 && r.active != 0 && r.lap > 0 && r.lap <= r.total &&
            r.invalidLap == 0 && r.pit == 0 && r.caution == 0 && r.paused == 0 && r.rain == 0 && r.red == 0 &&
            (16...18).contains(r.compound) && fresh(&r,1,time) != 0 && fresh(&r,2,time) != 0 &&
            fresh(&r,7,time) != 0 && fresh(&r,10,time) != 0
    }

    private func wear(_ r: Race) -> [Double] {
        let w = r.wearExact
        return [Double(w.0),Double(w.1),Double(w.2),Double(w.3)]
    }

    mutating func observe(_ r: Race, packet: Int, event: Int32, at time: Double) {
        guard event != CANCEL_CALL, usable(r,at:time) else { self = Stint(); return }
        let id = SetID(r)
        if set != id || time < lastPacket || time-lastPacket >= 3 || r.age < age ||
            r.age > age+1 || r.lap < lap || r.lap > lap+1 {
            self = Stint()
            set = id
            lap = r.lap
        }
        age = r.age
        lastPacket = time
        if packet == 2 && r.lap == lap+1 {
            if crossing != nil { samples.removeAll() }
            crossing = (time,r.frame.2)
            lap = r.lap
        }
        guard packet == 10 else { return }
        let current = wear(r)
        guard current.allSatisfy({ (0...100).contains($0) }) else { self = Stint(); return }
        if zip(current,previousWear).contains(where: { $0 < $1 }) {
            samples.removeAll()
            crossing = nil
        }
        previousWear = current
        // Ignore the initial partial lap. Use the first fresh damage packet after
        // each crossing, never a cached pre-line reading or a late mid-lap packet.
        guard let start = crossing, r.frame.10 >= start.frame else { return }
        crossing = nil
        guard time-start.time <= 1 else { samples.removeAll(); return }
        samples.append(current)
        if samples.count > 4 { samples.removeFirst() }
    }

    func forecast(_ r: Race, at time: Double) -> TireForecast? {
        guard usable(r,at:time), set == SetID(r), lap == r.lap, age == r.age,
              time >= lastPacket, time-lastPacket < 3 else { return nil }
        let current = wear(r)
        guard current == previousWear else { return nil }
        let names = ["Rear left","Rear right","Front left","Front right"]
        if let i = current.indices.max(by: { current[$0] < current[$1] }), current[i] >= 65 {
            return TireForecast(lapsLeft:0, reason:"\(names[i]) has reached the 65% wear planning point.", reached:true)
        }
        guard crossing == nil, samples.count >= 3, let latest = samples.last else { return nil }
        var limiting: (wheel: Int, laps: Double, rate: Double)?
        for i in current.indices {
            let rates = zip(samples.dropFirst(),samples).map { $0[i]-$1[i] }
            // Suppress flat, erratic or suddenly accelerating wear on any wheel.
            guard let low = rates.min(), let high = rates.max(), low >= 0.1,
                  high <= low*1.6, current[i]-latest[i] <= high*1.6 else { return nil }
            let laps = (65-current[i])/high
            if laps < (limiting?.laps ?? .infinity) { limiting = (i,laps,high) }
        }
        guard let limit = limiting else { return nil }
        let rate = String(format:"%.1f",limit.rate)
        let detail = "\(names[limit.wheel]) limits the stint. Peak wear \(rate) points per lap over \(samples.count-1) green laps. Target 65%."
        return TireForecast(lapsLeft:Int(limit.laps), reason:detail, reached:false)
    }
}
