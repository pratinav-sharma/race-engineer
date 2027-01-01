import Foundation

// Short spoken answers read straight from the live data.
enum RaceAnswers {
    // A tenth is as fine as a driver can use.
    static func seconds(_ ms: Int) -> String {
        ms >= 60_000 ? "\(ms/60_000) minute\(ms < 120_000 ? "" : "s") \((ms%60_000)/1000)" : String(format:"%.1f",Double(ms)/1000)
    }
    static func tenths(_ ms: Int) -> String {
        let n = max(1,(abs(ms)+50)/100)
        return n == 1 ? "a tenth" : n < 10 ? "\(n) tenths" : seconds(abs(ms))+" seconds"
    }

    // Reasons are written for the screen. Spell them out for the voice.
    static func spoken(_ text: String) -> String {
        var line = text
        for (pattern,word) in [(#"(\d)s\b"#,"$1 seconds"),(#"(\d)%"#,"$1 percent"),(#"\bP(\d)"#,"P $1"),(#"\bERS\b"#,"battery"),(#"≈ ?"#,"about ")] {
            line = line.replacingOccurrences(of:pattern,with:word,options:.regularExpression)
        }
        return line
    }

    // Nil when this topic is answered elsewhere.
    static func line(_ query: RaceQuery, race: Race, story: LapStory, trends: (ahead: GapChange?, behind: GapChange?), at time: Double) -> String? {
        var r = race
        guard fresh(&r,2,time) != 0, r.pos > 0 else { return "No timing data right now." }
        func rival(_ position: Int32) -> Car? {
            let found = (0..<Int32(MAX_CARS)).map { carAt(&r,$0) }.filter { $0.active != 0 && $0.position == position }
            return found.count == 1 ? found[0] : nil
        }
        func slot(_ position: Int32) -> Int32? { (0..<Int32(MAX_CARS)).first { let c = carAt(&r,$0); return c.active != 0 && c.position == position } }
        let behind = r.behind > 0 ? Int(r.behind) : nil, ahead = r.pos > 1 && r.gap > 0 ? Int(r.gap) : nil
        switch query.topic {
        case .gap:
            switch query.car {
            case .leader:
                if r.pos == 1 { return "You're leading."+(behind.map { " \(seconds($0)) behind you." } ?? "") }
                return r.toLeader > 0 ? "Leader is \(seconds(Int(r.toLeader))) ahead." : "No gap to the leader right now."
            case .behind:
                guard let behind else { return rival(r.pos+1) == nil ? "Nobody behind you." : "No gap behind right now." }
                return "Car behind is \(seconds(behind)) back."+(trends.behind.flatMap { move($0,ahead:false) } ?? "")
            case .ahead:
                if r.pos == 1 { return "You're leading. Nobody ahead." }
                guard let ahead else { return "No gap ahead right now." }
                return "Car ahead is \(seconds(ahead)) up the road."+(trends.ahead.flatMap { move($0,ahead:true) } ?? "")
            case .none:
                let parts = [ahead.map { "\(seconds($0)) ahead." },behind.map { "\(seconds($0)) behind." }].compactMap { $0 }
                return parts.isEmpty ? "No gaps right now." : parts.joined(separator:" ")
            }
        case .closing:
            if query.car == .leader, r.pos > 2 {
                guard r.toLeader > 0 else { return "No gap to the leader right now." }
                let gap = "Leader is \(seconds(Int(r.toLeader))) ahead"
                guard let lap = story.leaderChange else { return gap+"." }
                return gap+(abs(lap) < 100 ? ". No change last lap." : lap < 0 ? ". You took \(tenths(lap)) last lap." : ". You lost \(tenths(lap)) last lap.")
            }
            let front = query.car != .behind
            if front && r.pos == 1 { return "You're leading. Nobody ahead." }
            guard let gap = front ? ahead : behind else { return front ? "No gap ahead right now." : "No gap behind right now." }
            let place = front ? "Car ahead is \(seconds(gap)) up the road" : "Car behind is \(seconds(gap)) back"
            if let lap = story.change(ahead:front), story.slot(ahead:front) == slot(front ? r.pos-1 : r.pos+1) {
                if abs(lap) < 100 { return place+". Nothing in it over the last lap." }
                let closer = lap < 0
                return place+(front ? (closer ? ". You took " : ". You lost ") : (closer ? ". They took " : ". You pulled "))+tenths(lap)+" last lap."
            }
            return place+"."+((front ? trends.ahead : trends.behind).flatMap { move($0,ahead:front) } ?? "")
        case .rivalPace:
            let front = query.car != .behind
            if front && r.pos == 1 && query.car != .leader { return "You're leading. Nobody ahead." }
            let who = query.car == .leader ? "Leader" : front ? "Car ahead" : "Car behind"
            guard let car = rival(query.car == .leader ? 1 : front ? r.pos-1 : r.pos+1), car.lastMS > 0 else { return "No lap time for that car yet." }
            guard r.lastMS > 0, car.pit == 0 else { return "\(who) did a \(clock(Int(car.lastMS)))." }
            let delta = Int(r.lastMS)-Int(car.lastMS)
            return abs(delta) < 50 ? "\(who) matched you last lap." : "\(who) was \(tenths(delta)) \(delta > 0 ? "quicker" : "slower") than you last lap."
        case .position:
            return r.pos == 1 ? "P 1. You're leading." : "P \(r.pos)."+(ahead.map { " \(seconds($0)) to the car ahead." } ?? "")
        case .lapsLeft:
            guard fresh(&r,1,time) != 0, r.total >= r.lap else { return "Lap \(r.lap)." }
            let left = Int(r.total-r.lap)
            return left == 0 ? "This is the last lap." : "Lap \(r.lap) of \(r.total). \(left) to go after this one."
        case .penalties:
            let stops = carAt(&r,r.player).penalties
            var parts = [String]()
            if stops > 0 { parts.append("You have \(stops == 1 ? "a penalty" : "\(stops) penalties") to serve in the pits.") }
            if r.penalty > 0 { parts.append("\(r.penalty) seconds of penalties.") }
            if parts.isEmpty { parts.append("No penalties.") }
            if r.warnings > 0 { parts.append("\(r.warnings) warning\(r.warnings == 1 ? "" : "s").") }
            return parts.joined(separator:" ")
        case .lapTime:
            guard r.lastMS > 0 else { return "No lap time yet." }
            guard fresh(&r,11,time) != 0, r.bestMS > 0 else { return "Last lap \(clock(Int(r.lastMS)))." }
            let off = Int(r.lastMS)-Int(r.bestMS)
            return "Last lap \(clock(Int(r.lastMS))). "+(off < 50 ? "Your best so far." : "\(tenths(off)) off your best.".capitalizedFirst)
        default: return nil
        }
    }

    private static func move(_ change: GapChange, ahead: Bool) -> String? {
        switch change {
        case .closing(let n): return ahead ? " You're closing, \(tenths(n*100)) in five seconds." : " Closing, \(tenths(n*100)) in five seconds."
        case .opening: return ahead ? " Gap's opening." : " You're pulling away."
        case .steady: return " Holding steady."
        case .variable: return nil
        }
    }
    static func clock(_ ms: Int) -> String {
        ms < 60_000 ? seconds(ms) : String(format:"%d %04.1f",ms/60_000,Double(ms%60_000)/1000)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased()+dropFirst() }
}

// Compares the gaps at each timing line, so the lap call says what changed
// and who is coming, not just the numbers on the screen.
struct LapStory {
    private struct Side: Equatable { let slot: Int32; let gap: Int }
    private struct Line { let lap: Int; let ahead, behind: Side?; let leader: Int }
    private var session: UInt64 = 0
    private var lines = [Line]()
    private var lap: Int32 = 0
    private var dirty = false
    static let near = 6_000

    mutating func observe(_ state: Race, packet: Int, at time: Double) {
        var r = state
        if session != r.uid || r.lap < lap { self = LapStory(); session = r.uid; lap = r.lap }
        guard packet == 2, r.race != 0, r.active != 0 else { return }
        if r.caution != 0 || r.red != 0 || r.pit != 0 { dirty = true }
        guard r.lap > lap else { return }
        let next = r.lap == lap+1
        lap = r.lap
        // A lap behind a safety car or through the pits says nothing about pace.
        if dirty || !next { lines = [] }
        dirty = r.caution != 0 || r.red != 0 || r.pit != 0
        guard !dirty else { return }
        func side(_ position: Int32) -> Side? {
            let slots = (0..<Int32(MAX_CARS)).filter { let c = carAt(&r,$0); return c.active != 0 && c.position == position }
            guard slots.count == 1, let slot = slots.first, carAt(&r,slot).pit == 0 else { return nil }
            let gap = Int(position < r.pos ? r.gap : carAt(&r,slot).gap)
            return gap > 0 ? Side(slot:slot,gap:gap) : nil
        }
        lines.append(Line(lap:Int(r.lap),ahead:r.pos > 1 ? side(r.pos-1) : nil,behind:side(r.pos+1),leader:Int(r.toLeader)))
        if lines.count > 3 { lines.removeFirst() }
    }

    private func side(_ line: Line, _ ahead: Bool) -> Side? { ahead ? line.ahead : line.behind }
    // Change over the last full lap against the same car. Negative is closer.
    func change(ahead: Bool, before: Int = 0) -> Int? {
        guard lines.count >= 2+before, let new = side(lines[lines.count-1-before],ahead), let old = side(lines[lines.count-2-before],ahead),
              new.slot == old.slot, abs(new.gap-old.gap) < 5_000 else { return nil }
        return new.gap-old.gap
    }
    func slot(ahead: Bool) -> Int32? { lines.last.flatMap { side($0,ahead)?.slot } }
    // Whoever leads. A change of leader shows up as a jump, which is ignored.
    var leaderChange: Int? {
        guard lines.count >= 2 else { return nil }
        let new = lines[lines.count-1].leader, old = lines[lines.count-2].leader
        return new > 0 && old > 0 && abs(new-old) < 3_000 ? new-old : nil
    }
    // Laps until the gap is gone. Two laps must agree, because one proves nothing.
    private func laps(ahead: Bool) -> Int? {
        guard let last = change(ahead:ahead), let prior = change(ahead:ahead,before:1), last <= -100, prior <= -100,
              let gap = side(lines[lines.count-1],ahead)?.gap, gap > 1_200 else { return nil }
        return Int((Double(gap-800)/(Double(-last-prior)/2)).rounded(.up))
    }

    // The routine call at the start of a lap. Nil leaves it to the standard one.
    func call(_ r: Race) -> String? {
        guard let line = lines.last, line.lap == Int(r.lap), lines.count >= 2 else { return nil }
        let left = Int(r.total-r.lap)
        func part(_ ahead: Bool) -> (text: String, weight: Int)? {
            guard let now = side(line,ahead), now.gap <= Self.near else { return nil }
            let gap = RaceAnswers.seconds(now.gap)
            let base = ahead ? "\(gap) to the car ahead" : "Car behind at \(gap)"
            guard let moved = change(ahead:ahead) else { return (base+".",1) }
            if abs(moved) < 100 { return (base+", no change.",1) }
            let amount = RaceAnswers.tenths(moved)
            if moved > 0 { return (base+(ahead ? ", you lost \(amount)." : ", you pulled \(amount)."),2) }
            let when = laps(ahead:ahead).flatMap { $0 <= 8 && $0 <= left ? $0 : nil }
            let soon = when.map { " \(ahead ? "You'll have them" : "They'll be with you") in about \($0) lap\($0 == 1 ? "" : "s")." } ?? ""
            return (base+(ahead ? ", you took \(amount)." : ", they took \(amount).")+soon,when == nil ? 3 : 4)
        }
        let parts = [part(true),part(false)].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        // Both stories only when both matter, to keep it short.
        let top = parts.map(\.weight).max()!
        let chosen = top >= 3 ? parts.filter { $0.weight >= 3 } : Array(parts.sorted { $0.weight > $1.weight }.prefix(1))
        return "P \(r.pos). "+chosen.map(\.text).joined(separator:" ")
    }
}
