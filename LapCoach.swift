import Foundation

// Coaches time trial laps against the player's own best pass through each corner.
// Everything here is measured from the lap. Nothing is a model of the ideal line.

// Starting estimates. Check them against a recorded drive before trusting the slip calls.
enum CoachLimits {
    static let lockSlip: Float = 0.30, spinSlip: Float = 0.25 // Slip ratio.
    static let balance: Float = 0.05 // Radians between the front and rear slip angles.
    static let slipTime = 0.15 // Seconds of slip before it counts.
    static let loss = 50 // Milliseconds worth mentioning.
    static let brakeMeters: Float = 8, throttleMeters: Float = 10, apexSpeed: Float = 4
    static let cornerDrop: Float = 12 // Speed change in km/h that makes a corner.
    static let laps = 12
}

struct Slip: OptionSet {
    let rawValue: Int
    static let frontLock = Slip(rawValue:1), rearLock = Slip(rawValue:2), spin = Slip(rawValue:4)
    static let understeer = Slip(rawValue:8), oversteer = Slip(rawValue:16)

    init(rawValue: Int) { self.rawValue = rawValue }
    init(speed: Float, throttle: Float, brake: Float, steer: Float, ratio r: [Float], angle a: [Float]) {
        var found: Slip = []
        if brake > 0.15, speed > 40 {
            if max(abs(r[2]),abs(r[3])) >= CoachLimits.lockSlip { found.insert(.frontLock) }
            if max(abs(r[0]),abs(r[1])) >= CoachLimits.lockSlip { found.insert(.rearLock) }
        } else if throttle > 0.3, brake < 0.05, speed > 30, max(abs(r[0]),abs(r[1])) >= CoachLimits.spinSlip {
            found.insert(.spin)
        }
        if abs(steer) > 0.08, speed > 50 {
            let front = (abs(a[2])+abs(a[3]))/2, rear = (abs(a[0])+abs(a[1]))/2
            if front-rear >= CoachLimits.balance { found.insert(.understeer) }
            if rear-front >= CoachLimits.balance { found.insert(.oversteer) }
        }
        self = found
    }
}

// One lap in columns, a few meters apart.
struct LapTrace: Codable, Equatable {
    var distance = [Float](), time = [Float]() // Meters, and milliseconds into the lap.
    var speed = [Float](), throttle = [Float](), brake = [Float](), steer = [Float]()
    var x = [Float](), z = [Float](), slip = [Int]()
    var sectors = [Float]() // Where sectors two and three start.

    var isEmpty: Bool { distance.isEmpty }
    var length: Float { distance.last ?? 0 }
    var hasMap: Bool {
        guard let left = x.min(), let right = x.max(), let low = z.min(), let high = z.max() else { return false }
        return max(right-left,high-low) > 50
    }

    // The last point at or before this distance.
    func index(_ d: Float) -> Int {
        var low = 0, high = distance.count
        while low < high {
            let middle = (low+high)/2
            if distance[middle] <= d { low = middle+1 } else { high = middle }
        }
        return max(0,low-1)
    }
    func value(_ column: KeyPath<LapTrace,[Float]>, at d: Float) -> Float {
        let values = self[keyPath:column]
        guard !values.isEmpty else { return 0 }
        let i = index(d)
        guard i+1 < values.count, d > distance[i], distance[i+1] > distance[i] else { return values[i] }
        return values[i]+(values[i+1]-values[i])*(d-distance[i])/(distance[i+1]-distance[i])
    }
    func range(_ from: Float, _ to: Float) -> Range<Int> {
        guard !isEmpty, to > from else { return 0..<0 }
        let first = distance[index(from)] < from ? index(from)+1 : index(from)
        return first..<max(first,index(to)+1)
    }
    func duration(_ kind: Slip, _ from: Float, _ to: Float) -> Double {
        range(from,to).dropFirst().reduce(0.0) { total, i in
            slip[i] & kind.rawValue == 0 ? total : total+Double(time[i]-time[i-1])/1000
        }
    }
}

struct Corner: Codable, Equatable {
    var start: Float, apex: Float, end: Float
    var name: String // "Slow right"
    var sector: Int
    var order: Int? // Set when a sector has several alike.

    var place: String { "\(name)\(order.map { " \($0)" } ?? ""), sector \(sector)" }
    var spoken: String {
        let ordinals = ["first","second","third","fourth","fifth","sixth","seventh","eighth"]
        let which = order.flatMap { ordinals.indices.contains($0-1) ? ordinals[$0-1]+" " : nil } ?? ""
        return "\(which)\(name.lowercased()) in sector \(sector)"
    }

    // Speed minima split the lap into stretches, one for each corner and the road around it.
    static func find(in lap: LapTrace) -> [Corner] {
        let step: Float = 5
        let speeds = stride(from:Float(0),through:lap.length,by:step).map { d in
            [-10,-5,0,5,10].map { lap.value(\.speed,at:min(max(d+Float($0),0),lap.length)) }.reduce(0,+)/5
        }
        guard speeds.count > 20 else { return [] }
        var apexes = [(low: Int, peak: Int)]()
        var peak = 0, low = 0, falling = false
        for (i,v) in speeds.enumerated() {
            if falling {
                if v < speeds[low] { low = i }
                if v > speeds[low]+CoachLimits.cornerDrop { apexes.append((low,peak)); falling = false; peak = i }
            } else {
                if v > speeds[peak] { peak = i }
                if v < speeds[peak]-CoachLimits.cornerDrop { falling = true; low = i }
            }
        }
        if falling, speeds[speeds.count-1] > speeds[low]+2 { apexes.append((low,peak)) }
        var corners = [Corner]()
        for (n,item) in apexes.enumerated() {
            let apex = Float(item.low)*step
            var start: Float = 0
            if n > 0 {
                // Leave the exit with the last corner and the braking with this one.
                let last = corners[n-1].apex, top = Float(item.peak)*step
                start = max(last+(top-last)/2,top-80)
                corners[n-1].end = start
            }
            let turn = lap.range(apex-30,apex+30).reduce(Float(0)) { $0+lap.steer[$1] }
            let slowest = speeds[item.low]
            let pace = slowest < 130 ? "Slow" : slowest < 210 ? "Medium" : "Fast"
            corners.append(Corner(start:start,apex:apex,end:lap.length,name:pace+(turn < 0 ? " left" : " right"),
                                  sector:1+lap.sectors.filter { $0 <= apex }.count))
        }
        for i in corners.indices {
            let alike = corners.indices.filter { corners[$0].name == corners[i].name && corners[$0].sector == corners[i].sector }
            if alike.count > 1 { corners[i].order = alike.firstIndex(of:i).map { $0+1 } }
        }
        return corners
    }
}

// What the player did in one corner on one lap.
struct Pass: Equatable {
    var time = 0, entry = 0 // Milliseconds. Entry ends at the apex of the best lap.
    var exit: Int { time-entry }
    var brake: Float?, power: Float? // Where braking starts and full throttle returns.
    var slowest: Float = 0
    var frontLock = 0.0, rearLock = 0.0, spin = 0.0
    var understeer = 0.0, entryOversteer = 0.0, exitOversteer = 0.0
    var cut = false // Track limits here.
    var proven = true // The game stops reporting cuts after the first one, so later corners can't be a best.
    let end: Float

    init(_ lap: LapTrace, _ c: Corner, invalidAt: Float?) {
        end = c.end
        let from = lap.value(\.time,at:c.start), middle = lap.value(\.time,at:c.apex)
        time = Int((lap.value(\.time,at:c.end)-from).rounded())
        entry = Int((middle-from).rounded())
        brake = lap.range(c.start,c.apex).first { lap.brake[$0] >= 0.1 }.map { lap.distance[$0] }
        let near = lap.range(max(c.start,c.apex-60),min(c.end,c.apex+60))
        let bottom = near.min { lap.speed[$0] < lap.speed[$1] }
        slowest = bottom.map { lap.speed[$0] } ?? 0
        let turn = bottom.map { lap.distance[$0] } ?? c.apex
        power = lap.range(turn,c.end).first { lap.throttle[$0] >= 0.95 }.map { lap.distance[$0] }
        frontLock = lap.duration(.frontLock,c.start,c.end)
        rearLock = lap.duration(.rearLock,c.start,c.end)
        spin = lap.duration(.spin,turn,c.end)
        understeer = lap.duration(.understeer,c.start,c.end)
        entryOversteer = lap.duration(.oversteer,c.start,turn)
        exitOversteer = lap.duration(.oversteer,turn,c.end)
        // The game can take a moment to call a cut.
        if let invalidAt {
            cut = invalidAt >= c.start && invalidAt < c.end+60
            proven = invalidAt >= c.end+60
        }
    }
}

// The one change most likely to win the time back.
enum Fix: Equatable {
    case frontLock, rearLock, spin, exitOversteer, entryOversteer, understeer
    case brakeLater(Int), brakeSooner(Int), lift, carry(Int), power(Int), line

    init(_ p: Pass, against best: Pass) {
        func more(_ a: Double, _ b: Double) -> Bool { a >= CoachLimits.slipTime && a >= b+0.1 }
        func meters(_ m: Float) -> Int { max(5,Int((m/5).rounded())*5) }
        let entry = p.entry-best.entry >= p.exit-best.exit
        let braked = p.brake.flatMap { a in best.brake.map { a-$0 } } ?? 0 // Positive is later.
        // Never reaching full throttle counts to the end of the corner.
        let powered = (p.power ?? p.end)-(best.power ?? best.end)
        let carried = best.slowest-p.slowest
        if more(p.frontLock,best.frontLock) { self = .frontLock }
        else if more(p.rearLock,best.rearLock) { self = .rearLock }
        else if entry && more(p.entryOversteer,best.entryOversteer) { self = .entryOversteer }
        else if !entry && more(p.exitOversteer,best.exitOversteer) { self = .exitOversteer }
        else if !entry && more(p.spin,best.spin) { self = .spin }
        else if entry && p.brake != nil && best.brake == nil { self = .lift }
        else if entry && braked <= -CoachLimits.brakeMeters { self = .brakeLater(meters(-braked)) }
        else if braked >= CoachLimits.brakeMeters { self = .brakeSooner(meters(braked)) }
        else if more(p.understeer,best.understeer) { self = .understeer }
        else if !entry && powered >= CoachLimits.throttleMeters { self = .power(meters(powered)) }
        else if carried >= CoachLimits.apexSpeed { self = .carry(Int(carried.rounded())) }
        else if braked <= -CoachLimits.brakeMeters { self = .brakeLater(meters(-braked)) }
        else if powered >= CoachLimits.throttleMeters { self = .power(meters(powered)) }
        else { self = .line }
    }

    // Said on the straight before the corner, so every word has to earn its place.
    var cue: String {
        switch self {
        case .frontLock, .rearLock: return "Softer on the brakes"
        case .spin: return "Squeeze the throttle"
        case .exitOversteer: return "Straighten up before full throttle"
        case .entryOversteer: return "Smoother turn-in"
        case .understeer: return "Slow it down more before you turn"
        case .brakeLater(let m): return "Brake \(m) meters later"
        case .brakeSooner(let m): return "Brake \(m) meters earlier"
        case .lift: return "Just lift, don't brake"
        case .carry(let v): return "Carry \(v) more through the apex"
        case .power: return "Back on the power sooner"
        case .line: return "Copy your best line"
        }
    }
    var detail: String {
        switch self {
        case .frontLock: return "The front tires locked under braking."
        case .rearLock: return "The rear tires locked under braking."
        case .spin: return "The rear tires spun up on the exit."
        case .exitOversteer: return "The rear slid on the exit."
        case .entryOversteer: return "The rear slid as you turned in."
        case .understeer: return "The front tires slid wide."
        case .brakeLater(let m): return "You braked about \(m) m before your best marker."
        case .brakeSooner(let m): return "You braked about \(m) m after your best marker and it cost you."
        case .lift: return "You braked here. Your best pass only lifted."
        case .carry(let v): return "You were \(v) km/h slower at the apex."
        case .power(let m): return "Full throttle came about \(m) m later."
        case .line: return "Nothing stands out in your braking, speed or throttle. Look at your line."
        }
    }
}

struct TrialLap: Codable, Equatable, Identifiable {
    let id: Int
    var milliseconds: Int
    var invalidAt: Float?
    var trace: LapTrace
    var valid: Bool { invalidAt == nil }
}

// One track's best lap and the latest session on it.
struct TrialLog: Codable, Equatable {
    var key = "", track = -1, wet = false
    var session: UInt64 = 0 // The game session these laps belong to.
    var corners = [Corner]()
    var record: TrialLap?
    var laps = [TrialLap]()
    private(set) var kept = [TrialLap]() // Older laps that still hold the best pass through a corner.
    // Worked out again from the traces whenever the corners move.
    private(set) var passes = [Int:[Pass]]()
    private(set) var bests = [Pass]()
    private enum CodingKeys: String, CodingKey { case key, track, wet, session, corners, record, laps, kept }

    init(key: String = "", track: Int = -1, wet: Bool = false) {
        self.key = key
        self.track = track
        self.wet = wet
    }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy:CodingKeys.self)
        key = try box.decode(String.self,forKey:.key)
        track = try box.decode(Int.self,forKey:.track)
        wet = try box.decode(Bool.self,forKey:.wet)
        corners = try box.decode([Corner].self,forKey:.corners)
        record = try box.decodeIfPresent(TrialLap.self,forKey:.record)
        laps = try box.decode([TrialLap].self,forKey:.laps)
        session = try box.decodeIfPresent(UInt64.self,forKey:.session) ?? 0
        kept = try box.decodeIfPresent([TrialLap].self,forKey:.kept) ?? []
        measure()
    }

    // The best lap plus the best pass through every corner.
    var ideal: Int? { bests.isEmpty ? nil : bests.reduce(0) { $0+$1.time } }
    var nextID: Int { (all.map(\.id).max() ?? 0)+1 }

    private var all: [TrialLap] { laps+kept+[record].compactMap { $0 } }

    mutating func add(_ lap: TrialLap) {
        laps.append(lap)
        if laps.count > CoachLimits.laps { kept.append(laps.removeFirst()) }
        if lap.valid, lap.milliseconds < record?.milliseconds ?? Int.max {
            record = lap
            corners = Corner.find(in:lap.trace)
        }
        measure()
        trim()
    }
    mutating func startSession(_ id: UInt64) {
        session = id
        kept += laps
        laps = []
        measure()
        trim()
    }

    // Keep only older laps that still own a best corner, and the most useful of those.
    private mutating func trim() {
        func owned(_ lap: TrialLap) -> Int {
            guard lap.id != record?.id, let mine = passes[lap.id], mine.count == bests.count else { return 0 }
            return zip(mine,bests).filter { $0 == $1 }.count
        }
        let ranked = kept.map { ($0,owned($0)) }.filter { $0.1 > 0 }.sorted { ($0.1,$0.0.id) > ($1.1,$1.0.id) }
        let next = ranked.prefix(6).map(\.0)
        guard next != kept else { return }
        kept = next
        measure()
    }

    private mutating func measure() {
        passes = [:]
        for lap in all where passes[lap.id] == nil {
            passes[lap.id] = corners.map { Pass(lap.trace,$0,invalidAt:lap.invalidAt) }
        }
        bests = corners.indices.compactMap { i in
            passes.keys.sorted().compactMap { passes[$0]?[i] }.filter(\.proven).min { $0.time < $1.time }
        }
        if bests.count != corners.count { bests = [] }
    }

    struct Loss: Equatable, Identifiable {
        var id: Int { index }
        let index: Int
        let corner: Corner
        let pass: Pass, best: Pass
        var milliseconds: Int { pass.time-best.time }
        var fix: Fix? { milliseconds >= CoachLimits.loss ? Fix(pass,against:best) : nil }
    }
    func losses(_ lap: Int) -> [Loss] {
        guard let mine = passes[lap], mine.count == bests.count else { return [] }
        return corners.indices.map { Loss(index:$0,corner:corners[$0],pass:mine[$0],best:bests[$0]) }
    }
}

// Values for the live screen.
struct TrialBoard: Equatable {
    var call = RaceCall(.hold,"Time trial","Set a clean lap","Finish one full lap and I’ll find you time.")
    var delta: Int? // Against the best lap at this point on track. Negative is faster.
    var last = 0, best = 0, ideal = 0, rival = 0
    var lastValid = true
    var focus: Int?
    var distance: Float = 0
}

struct LapCoach {
    private struct Sample {
        var frame: UInt32 = 0
        var lap = 0, ms = 0, last = 0, sector = 0
        var distance: Float?, invalid = false, driving = false
        var speed: Float?, throttle: Float = 0, brake: Float = 0, steer: Float = 0
        var ratio: [Float]?, angle = [Float]()
        var x: Float = 0, z: Float = 0
    }
    private struct Running {
        let number: Int
        var trace = LapTrace()
        var invalidAt: Float?
        var broken = false
        var slips = [Int]() // One for each frame since the last stored point.
        var done = 0 // Corners already passed.
    }
    private struct Focus: Equatable {
        var loss: TrialLog.Loss
        var tries = 0
        var cued = false
        var gained: Int?
    }

    private(set) var log = TrialLog()
    private(set) var active = false
    private(set) var board = TrialBoard()
    private(set) var finishedLaps = 0
    private let folder: URL?
    private var session: UInt64?
    private var carried = false // No lap finished in this session yet, so the last one still shows.
    private var pending: Sample?
    private var running: Running?
    private var trackLength: Float = 0
    private var focus: Focus?
    private var skipped: (corner: Float, laps: Int)? // A corner that three laps of advice did not fix.
    private var summary: [String] = [] // The lap call, longest first.
    private var praise: String?
    private var praiseUntil: Float = 0
    private var slipSeen = false
    private var praised = false // Said aloud. The screen keeps it a little longer.
    private var speaking: (corner: Float, line: String)?

    init(folder: URL? = nil) { self.folder = folder }

    mutating func interrupt() {
        pending = nil
        running = nil
        summary = []
        praise = nil
        speaking = nil
        board.delta = nil
        active = false
        updateCall()
    }

    // Returns true when a lap was added, so the caller can save.
    mutating func observe(_ state: Race, packet: Int, at time: Double) -> Bool {
        var r = state
        if packet == 1 || session != r.uid {
            guard fresh(&r,1,time) != 0, r.timeTrial != 0 else {
                if active { interrupt() }
                return false
            }
            begin(r)
        }
        guard active else { return false }
        if r.paused != 0 { pending = nil; return false }
        board.rival = Int(r.rival.lapMS)
        let frame: UInt32
        switch packet {
        case 0: frame = r.frame.0
        case 2: frame = r.frame.2
        case 6: frame = r.frame.6
        case 13: frame = r.frame.13
        default: return false
        }
        // Packets of one frame arrive in any order. Use them once the next frame starts.
        var added = false
        if pending?.frame != frame {
            if let whole = pending { added = take(whole) }
            pending = Sample(frame:frame,x:pending?.x ?? 0,z:pending?.z ?? 0)
        }
        switch packet {
        case 0:
            pending?.x = r.worldX
            pending?.z = r.worldZ
        case 2:
            pending?.lap = Int(r.lap)
            pending?.ms = Int(r.currentMS)
            pending?.last = Int(r.lastMS)
            pending?.sector = Int(r.sector)
            pending?.distance = r.lapDistance.isFinite ? r.lapDistance : nil
            pending?.invalid = r.invalidLap != 0
            pending?.driving = r.active != 0 && r.pit == 0
        case 6:
            pending?.speed = Float(r.speed)
            pending?.throttle = r.throttle
            pending?.brake = r.brake
            pending?.steer = r.steer
        default:
            pending?.ratio = [r.slip.0,r.slip.1,r.slip.2,r.slip.3]
            pending?.angle = [r.slipAngle.0,r.slipAngle.1,r.slipAngle.2,r.slipAngle.3]
        }
        return added
    }

    private mutating func begin(_ r: Race) {
        let key = "\(r.trackId)-\(r.formula)-\(r.rain != 0 ? "wet" : "dry")"
        trackLength = Float(r.trackLength)
        if session != r.uid || log.key != key {
            interrupt()
            session = r.uid
            log = Self.load(key,from:folder) ?? TrialLog(key:key,track:Int(r.trackId),wet:r.rain != 0)
            carried = log.session != r.uid
            slipSeen = false
            focus = nil
            skipped = nil
            finishedLaps = 0
            board = TrialBoard()
            board.best = log.record?.milliseconds ?? 0
            board.ideal = log.ideal ?? 0
            if !carried, let lap = log.laps.last {
                board.last = lap.milliseconds
                board.lastValid = lap.valid
                chooseFocus(lap.id)
            }
        }
        active = true
        updateCall()
    }

    private mutating func take(_ s: Sample) -> Bool {
        guard let d = s.distance, let speed = s.speed else { return false }
        guard s.driving else { running = nil; board.delta = nil; return false }
        var added = false
        if let lap = running, s.lap == lap.number+1 {
            added = finish(lap,milliseconds:s.last)
            running = nil
        } else if let lap = running, s.lap != lap.number || d < lap.trace.length-5 || Float(s.ms)+1 < lap.trace.time.last ?? 0 {
            running = nil // Restarted, or rewound.
            speaking = nil
            praise = nil
        }
        if running == nil {
            guard d >= 0, d < 60, s.ms < 5000 else { board.delta = nil; updateCall(); return added }
            running = Running(number:s.lap)
            // A restarted lap gets its tip again.
            focus?.cued = false
            focus?.gained = nil
        }
        guard var lap = running else { return added }
        running = nil // Keeps one copy of the trace while it grows.
        if s.invalid, lap.invalidAt == nil { lap.invalidAt = d }
        if let ratio = s.ratio {
            slipSeen = true
            lap.slips.append(Slip(speed:speed,throttle:s.throttle,brake:s.brake,steer:s.steer,ratio:ratio,angle:s.angle).rawValue)
        }
        let last = lap.trace.length
        if lap.trace.isEmpty || d-last >= 3 {
            if d-last > 80 { lap.broken = true }
            if s.sector > lap.trace.sectors.count, s.sector < 3 { lap.trace.sectors.append(d) }
            lap.trace.distance.append(d)
            lap.trace.time.append(Float(s.ms))
            lap.trace.speed.append(speed)
            lap.trace.throttle.append(s.throttle)
            lap.trace.brake.append(s.brake)
            lap.trace.steer.append(s.steer)
            lap.trace.x.append(s.x)
            lap.trace.z.append(s.z)
            // One odd frame in a slow corner must not mark the whole stretch.
            lap.trace.slip.append((0..<5).map { 1 << $0 }.filter { bit in
                lap.slips.filter { $0 & bit != 0 }.count*2 > lap.slips.count
            }.reduce(0,|))
            lap.slips = []
        }
        board.distance = d
        board.delta = log.record.map { s.ms-Int($0.trace.value(\.time,at:d)) }
        running = lap
        pass(d)
        updateCall()
        return added
    }

    private mutating func pass(_ d: Float) {
        guard let lap = running else { return }
        var done = lap.done
        if let shown = speaking, d > shown.corner { speaking = nil }
        if praise != nil, d > praiseUntil { praise = nil }
        while done < log.corners.count, d >= log.corners[done].end {
            done += 1
        }
        running?.done = done
        // Judge the fix soon after the apex, while it is still clear which corner is meant.
        guard var target = focus, target.gained == nil, !lap.broken,
              let old = log.laps.last?.trace, log.corners.indices.contains(target.loss.index) else { return }
        let c = log.corners[target.loss.index], check = min(c.end-15,c.apex+120)
        guard d >= check, lap.invalidAt == nil else { return }
        func spent(_ t: LapTrace) -> Float { t.value(\.time,at:check)-t.value(\.time,at:c.start) }
        let gain = Int((spent(old)-spent(lap.trace)).rounded())
        target.gained = gain
        focus = target
        speaking = nil
        guard gain >= CoachLimits.loss else { return }
        praise = "Better. \(Self.words(gain)) gained."
        praised = false
        let next = target.loss.index+1
        praiseUntil = next < log.corners.count ? log.corners[next].apex-60 : c.end
    }

    private mutating func finish(_ lap: Running, milliseconds: Int) -> Bool {
        var trace = lap.trace
        let unsaid = praise != nil && !praised ? focus : nil // The last corner has no road left to say it.
        speaking = nil
        praise = nil
        guard !lap.broken, let first = trace.distance.first, first < 60, trace.sectors.count == 2,
              trackLength > 500, trace.length > trackLength-80, trace.length < trackLength+80,
              milliseconds > 10_000, abs(Float(milliseconds)-(trace.time.last ?? 0)) < 2000 else { return false }
        // Close the lap at the line, so every lap covers the same road.
        let end = trackLength
        while let d = trace.distance.last, d >= end { trace.dropLast() }
        trace.extend(to:end,time:Float(milliseconds))
        trace.begin()
        if carried { log.startSession(session ?? 0); carried = false }
        let before = log.record?.milliseconds
        let done = TrialLap(id:log.nextID,milliseconds:milliseconds,invalidAt:lap.invalidAt,trace:trace)
        log.add(done)
        finishedLaps += 1
        chooseFocus(done.id)
        board.last = milliseconds
        board.lastValid = done.valid
        board.best = log.record?.milliseconds ?? 0
        board.ideal = log.ideal ?? 0
        summarize(done,before:before)
        if let unsaid, let gain = unsaid.gained, done.valid, summary.count == 1 {
            summary.insert("\(summary[0]) \(unsaid.loss.corner.spoken.capitalizedFirst), \(Self.words(gain)) better.",at:0)
        }
        return true
    }

    private mutating func chooseFocus(_ lap: Int) {
        let ranked = log.losses(lap).filter { $0.fix != nil && !$0.pass.cut }.sorted { $0.milliseconds > $1.milliseconds }
        let old = focus
        focus = nil
        if let held = skipped { skipped = held.laps > 1 ? (held.corner,held.laps-1) : nil }
        guard let worst = ranked.first else { return }
        // Corners can move a little with a new best lap. Match them by where they are.
        func same(_ a: Float, _ b: Float) -> Bool { abs(a-b) < 40 }
        if let old, let still = ranked.first(where: { same($0.corner.apex,old.loss.corner.apex) }),
           still.milliseconds*10 >= worst.milliseconds*7 {
            if old.tries < 2 { focus = Focus(loss:still,tries:old.tries+1); return }
            skipped = (still.corner.apex,3)
        }
        let open = ranked.first { loss in skipped.map { !same($0.corner,loss.corner.apex) } ?? true }
        focus = open.map { Focus(loss:$0) }
    }

    private mutating func summarize(_ lap: TrialLap, before: Int?) {
        let start: String
        if !lap.valid { start = "Lap invalid." }
        else if let before {
            let gap = before-lap.milliseconds
            start = gap > 0 ? "New best by \(Self.words(gap))." : gap == 0 ? "Matched your best." : "\(Self.words(-gap)) off."
        } else { start = "\(Self.clock(lap.milliseconds)). That's the benchmark." }
        summary = [start]
        guard let loss = focus?.loss, let fix = loss.fix else { return }
        let where_ = "\(loss.corner.spoken) cost \(Self.words(loss.milliseconds))."
        summary = ["\(start) The \(where_) \(fix.cue).","\(start) \(loss.corner.spoken.capitalizedFirst). \(fix.cue).",start]
    }

    // The next line to say, if there is road enough to say it before the next braking point.
    mutating func next(clear: Bool, quiet: Bool) -> String? {
        guard active, clear, let lap = running, let best = log.record?.trace, !log.bests.isEmpty else { return nil }
        guard !quiet else { summary = []; praise = nil; return nil }
        let d = lap.trace.length
        let index = log.corners.firstIndex { d < $0.apex }
        let brake = index.map { log.bests[$0].brake ?? log.corners[$0].apex-30 } ?? best.length
        let room = Double(best.value(\.time,at:brake)-best.value(\.time,at:d))/1000
        func fits(_ line: String) -> Bool { room >= Self.seconds(line) }
        // The corner at hand comes first.
        if let index, var target = focus, target.loss.index == index, !target.cued, let fix = target.loss.fix {
            let line = "Next corner. \(fix.cue)."
            if summary.isEmpty, room < 7, fits(line) {
                target.cued = true
                focus = target
                speaking = (min(log.corners[index].end,log.corners[index].apex+130),fix.cue)
                updateCall()
                return line
            }
            // The lap call already names the fix for a corner this close.
            if let full = summary.dropLast().first(where:fits), room < 12 {
                summary = []
                target.cued = true
                focus = target
                speaking = (min(log.corners[index].end,log.corners[index].apex+130),fix.cue)
                updateCall()
                return full
            }
        }
        if !summary.isEmpty {
            if let line = summary.first(where:fits) { summary = []; return line }
            if d > best.length*0.3 { summary = [] }
            return nil
        }
        if let line = praise, !praised, fits(line) {
            praised = true
            return line
        }
        return nil
    }

    func answer(_ question: CoachQuestion) -> String {
        guard let lap = log.laps.last, !carried else { return "Finish one full lap first." }
        switch question {
        case .focus:
            guard !log.bests.isEmpty else { return "Set a valid lap first." }
            guard let loss = focus?.loss ?? leftover, let fix = loss.fix else {
                return limits.map { "Track limits at the \($0.corner.spoken). The rest is close to your best." }
                    ?? "Nothing big. Every corner is close to your best."
            }
            return "\(loss.corner.spoken.capitalizedFirst), \(Self.words(loss.milliseconds)). \(fix.cue)."
        case .lap:
            let gap = lap.milliseconds-(log.record?.milliseconds ?? lap.milliseconds)
            return "\(Self.clock(lap.milliseconds)). " + (!lap.valid ? "Invalid lap." : gap > 0 ? "\(Self.words(gap)) off your best." : "That's your best.")
        case .ideal:
            guard let ideal = log.ideal, let best = log.record?.milliseconds else { return "Set a valid lap first." }
            return best-ideal < 10 ? "Your best lap used your best corners."
                : "Your best corners add up to \(Self.clock(ideal)). \(Self.words(best-ideal)) to find."
        case .balance:
            guard slipSeen else { return "No tire slip data from the game." }
            guard let passes = log.passes[lap.id], !passes.isEmpty else { return "Set a valid lap first." }
            let front = passes.filter { $0.understeer >= CoachLimits.slipTime }.count
            let rear = passes.filter { max($0.entryOversteer,$0.exitOversteer) >= CoachLimits.slipTime }.count
            func corners(_ n: Int) -> String { "\(n) corner\(n == 1 ? "" : "s")" }
            if front == 0 && rear == 0 { return "Balanced. No long slides last lap." }
            if front == rear { return "Even. Front and rear each slid in \(corners(front))." }
            return front > rear ? "Understeer. The front slid in \(corners(front)), the rear in \(rear)."
                                : "Oversteer. The rear slid in \(corners(rear)), the front in \(front)."
        }
    }

    // The biggest loss last lap, even in a corner the coach has moved on from.
    private var leftover: TrialLog.Loss? {
        guard let lap = log.laps.last else { return nil }
        return log.losses(lap.id).filter { $0.fix != nil && !$0.pass.cut }.max { $0.milliseconds < $1.milliseconds }
    }
    private var limits: TrialLog.Loss? { log.laps.last.flatMap { log.losses($0.id).first { $0.pass.cut } } }

    private mutating func updateCall() {
        let next: RaceCall
        board.focus = focus?.loss.index
        if let speaking, let loss = focus?.loss {
            next = RaceCall(.attack,"Next corner",speaking.line,loss.corner.place)
        } else if let praise {
            next = RaceCall(.hold,"Better",praise.replacingOccurrences(of:"Better. ",with:""),focus?.loss.corner.place ?? "")
        } else if let loss = focus?.loss, let fix = loss.fix {
            next = RaceCall(.hold,"Focus",fix.cue,"\(loss.corner.place). It cost \(Self.seconds(loss.milliseconds)). \(fix.detail)")
        } else if log.record == nil {
            next = TrialBoard().call
        } else if carried {
            next = RaceCall(.hold,"Time trial","Beat \(Self.short(board.best))","That’s your best lap here. Coaching starts after your next full lap.")
        } else if let loss = leftover {
            next = RaceCall(.hold,"Time trial","Keep pushing","\(loss.corner.place) still costs \(Self.seconds(loss.milliseconds)). We’ll come back to it.")
        } else if let loss = limits {
            next = RaceCall(.hold,"Track limits","Keep it inside the lines","\(loss.corner.place). The rest was close to your best.")
        } else if log.laps.count < 2 {
            next = RaceCall(.hold,"Time trial","Benchmark set","Every corner is compared with it from here.")
        } else {
            next = RaceCall(.hold,"Time trial","Keep pushing","Last lap no corner cost you more than 0.05s against your best.")
        }
        if board.call != next { board.call = next }
    }

    // Rough speaking time, with a breath before the braking point.
    static func seconds(_ line: String) -> Double { 0.7+0.32*Double(line.split(separator:" ").count) }
    static func seconds(_ ms: Int) -> String { String(format:"%.2fs",Double(ms)/1000) }
    static func short(_ ms: Int) -> String { String(format:"%d:%06.3f",ms/60000,Double(ms%60000)/1000) }
    static func clock(_ ms: Int) -> String {
        let tenths = (ms+50)/100
        let seconds = "\(tenths%600/10).\(tenths%10)"
        return tenths < 600 ? "\(seconds) seconds" : "\(tenths/600) minute\(tenths < 1200 ? "" : "s") \(seconds)"
    }
    static func words(_ ms: Int) -> String {
        if ms >= 950 { return String(format:"%.1f seconds",Double(ms)/1000) }
        if ms >= 95 { let n = (ms+50)/100; return "\(n) tenth\(n == 1 ? "" : "s")" }
        let n = max(1,(ms+5)/10)
        return "\(n) hundredth\(n == 1 ? "" : "s")"
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased()+dropFirst() }
}

private extension LapTrace {
    mutating func dropLast() {
        distance.removeLast(); time.removeLast(); speed.removeLast(); throttle.removeLast()
        brake.removeLast(); steer.removeLast(); x.removeLast(); z.removeLast(); slip.removeLast()
    }
    mutating func extend(to end: Float, time last: Float) {
        distance.append(end); time.append(last)
        speed.append(speed.last ?? 0); throttle.append(throttle.last ?? 0); brake.append(brake.last ?? 0)
        steer.append(steer.last ?? 0); x.append(x.first ?? 0); z.append(z.first ?? 0); slip.append(0)
    }
    mutating func begin() {
        guard let d = distance.first, d > 0 else { if !time.isEmpty { time[0] = 0 }; return }
        distance.insert(0,at:0); time.insert(0,at:0); speed.insert(speed[0],at:0); throttle.insert(throttle[0],at:0)
        brake.insert(brake[0],at:0); steer.insert(steer[0],at:0); x.insert(x[0],at:0); z.insert(z[0],at:0); slip.insert(0,at:0)
    }
}

// One small file for each track, in Application Support.
extension LapCoach {
    static let shelf = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
        .appendingPathComponent("TimeTrial",isDirectory:true)

    static func load(_ key: String, from folder: URL?) -> TrialLog? {
        guard let folder, let data = try? Data(contentsOf:folder.appendingPathComponent(key+".json")) else { return nil }
        return try? JSONDecoder().decode(TrialLog.self,from:data)
    }
    static func save(_ log: TrialLog, to folder: URL) {
        guard !log.key.isEmpty, let data = try? JSONEncoder().encode(log) else { return }
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try? data.write(to:folder.appendingPathComponent(log.key+".json"),options:.atomic)
    }
    // The track driven most recently.
    static func latest(in folder: URL?) -> TrialLog? {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(
            at:folder,includingPropertiesForKeys:[.contentModificationDateKey]) else { return nil }
        func date(_ file: URL) -> Date {
            (try? file.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        return files.filter { $0.pathExtension == "json" }.max { date($0) < date($1) }
            .flatMap { load($0.deletingPathExtension().lastPathComponent,from:folder) }
    }
}
