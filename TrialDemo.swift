import Foundation

// Three simulated time trial laps and the start of a fourth, as real packets through
// the live decoder. The circuit and the car are invented. Lap two locks the front
// tires at the third corner and lap three puts it right.
struct TrialDemo {
    static let rate = 20 // Frames a second, the game's usual setting.
    private static let length = 2050, sectors: [Float] = [650,1380]
    private struct Bend { let apex, length: Float, degrees: Float, speed: Float }
    private static let bends = [
        Bend(apex:470,length:90,degrees:100,speed:95), Bend(apex:800,length:80,degrees:-70,speed:150),
        Bend(apex:1190,length:110,degrees:160,speed:75), Bend(apex:1720,length:150,degrees:170,speed:120),
    ]
    struct Mistake {
        var early: Float = 0, slow: Float = 0, late: Float = 0 // Meters, km/h, meters.
        var lock = false, spin = false, slide = false, wide = false
    }
    private struct Point {
        var speed: Float = 0, throttle: Float = 0, brake: Float = 0, steer: Float = 0, ms: Float = 0
        var ratio: [Float] = [0,0,0,0], angle: [Float] = [0,0,0,0]
    }
    private struct Frame { let lap: Int, distance: Float, ms: Int, last: Int, point: Point }

    private let frames: [Frame]
    private let path: [(x: Float, z: Float)]
    let lapTimes: [Int]
    var count: Int { frames.count }

    init() {
        self.init([[2:Mistake(early:14),3:Mistake(late:18)],
                   [0:Mistake(slow:4),2:Mistake(slow:13,late:28,lock:true)],
                   [:]],tail:380)
    }

    // One entry for each full lap, then a few meters of the next one.
    init(_ laps: [[Int:Mistake]], tail: Float) {
        var path = [(x: Float, z: Float)](), heading: Float = 0, x: Float = 0, z: Float = 0
        for d in 0...Self.length {
            path.append((x,z))
            for b in Self.bends where abs(Float(d)-b.apex) < b.length/2 { heading += b.degrees * .pi/180/b.length }
            x += cos(heading); z += sin(heading)
        }
        let end = path[Self.length]
        self.path = path.enumerated().map { i,p in
            let share = Float(i)/Float(Self.length)
            return (p.x-end.x*share,p.z-end.z*share)
        }
        let step = 1000/Float(Self.rate)
        var frames = [Frame](), speed: Float = 60, times = [Int](), spare: Float = 0
        for d in stride(from:-140,to:0,by:3) {
            frames.append(Frame(lap:1,distance:Float(d),ms:0,last:0,point:Point(speed:216,throttle:1)))
        }
        for (n,mistakes) in (laps+[[:]]).enumerated() {
            let points = Self.drive(mistakes,from:speed)
            let total = points[Self.length].ms
            var clock = spare, i = 0
            while clock < total {
                while i < Self.length, points[i+1].ms <= clock { i += 1 }
                let gap = points[min(i+1,Self.length)].ms-points[i].ms
                let d = Float(i)+(gap > 0 ? (clock-points[i].ms)/gap : 0)
                if n == laps.count, d > tail { break }
                frames.append(Frame(lap:n+1,distance:d,ms:Int(clock),last:times.last ?? 0,point:points[i]))
                clock += step
            }
            guard n < laps.count else { break }
            spare = clock-total
            times.append(Int(total))
            speed = points[Self.length].speed/3.6
        }
        self.frames = frames
        lapTimes = times
    }

    private static func drive(_ mistakes: [Int:Mistake], from start: Float) -> [Point] {
        var points = [Point](), v = start, ms: Float = 0
        for i in 0...length {
            let d = Float(i)
            var p = Point(throttle:1)
            var limit = Float.infinity, target: Float = 0
            for (n,b) in bends.enumerated() {
                let m = mistakes[n] ?? Mistake()
                let slow = (b.speed-m.slow)/3.6, turn = b.apex-b.length/4-m.early, leave = b.apex+b.length/6+m.late
                if d < turn {
                    limit = min(limit,(slow*slow+2*32*(turn-d)).squareRoot())
                } else if d < leave {
                    limit = min(limit,slow)
                    target = 0.4
                }
                let near = 1-abs(d-b.apex)/(b.length/2)
                if near > 0 {
                    p.steer = (b.degrees > 0 ? 1 : -1)*min(0.5,0.2+near*0.4)
                    p.angle = [0.06,0.06,0.07,0.07]
                    if m.wide, d < b.apex { p.angle = [0.05,0.05,0.16,0.16] }
                    if m.slide, d > b.apex { p.angle = [0.18,0.18,0.06,0.06] }
                }
                if m.lock, d > turn-50, d < turn-8 { p.ratio = [-0.08,-0.08,-0.62,-0.2] }
                if m.spin, d > leave, d < leave+22 { p.ratio = [0.42,0.38,0,0] }
            }
            let free = (v*v+2*14*(1-v/92)).squareRoot()
            if limit < v-0.01 { p.brake = 0.9; p.throttle = 0 } else if limit < free { p.throttle = target }
            v = min(free,max(limit,8))
            p.speed = v*3.6
            p.ms = ms
            points.append(p)
            ms += 1000/v
        }
        return points
    }

    func packets(_ index: Int) -> [Data] {
        guard frames.indices.contains(index) else { return [] }
        let f = frames[index], p = f.point
        var list = [packet(0,1349,index),packet(2,1285,index),packet(6,1352,index),packet(13,273,index)]
        let spot = path[min(max(Int(f.distance),0),Self.length)]
        list[0].put(spot.x,29)
        list[0].put(spot.z,37)
        list[1].put(UInt32(f.last),29)
        list[1].put(UInt32(f.ms),33)
        list[1].put(f.distance,49)
        list[1][61] = 1
        list[1][62] = UInt8(f.lap)
        list[1][65] = UInt8(Self.sectors.filter { $0 <= f.distance }.count)
        list[1][74] = 2
        list[2].put(UInt16(p.speed),29)
        list[2].put(p.throttle,31)
        list[2].put(p.steer,35)
        list[2].put(p.brake,39)
        for i in 0..<4 {
            list[3].put(p.ratio[i],29+64+4*i)
            list[3].put(p.angle[i],29+80+4*i)
        }
        if index % 10 == 0 {
            var session = packet(1,753,index)
            session.put(UInt16(Self.length),29+4)
            session[29+6] = 18
            session[29+7] = 255
            list.insert(session,at:0)
        }
        return list
    }

    private func packet(_ id: UInt8, _ size: Int, _ index: Int) -> Data {
        var p = Data(count:size)
        p.put(UInt16(2025),0)
        p[2] = 25; p[5] = 1; p[6] = id; p[7] = 97; p[28] = 255
        p.put(UInt32(index),23)
        return p
    }
}

private extension Data {
    mutating func put(_ value: UInt16, _ at: Int) { for i in 0..<2 { self[at+i] = UInt8(truncatingIfNeeded:value >> (8*i)) } }
    mutating func put(_ value: UInt32, _ at: Int) { for i in 0..<4 { self[at+i] = UInt8(truncatingIfNeeded:value >> (8*i)) } }
    mutating func put(_ value: Float, _ at: Int) { put(value.bitPattern,at) }
}
