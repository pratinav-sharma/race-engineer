import Foundation

// A debrief is a record of observations, not an official classification.
// The decoder supplies the previous lap time on the first packet of the next lap.
struct Debrief: Codable, Equatable {
    struct Lap: Codable, Equatable, Identifiable {
        var id: Int { number }
        let number: Int
        let start: Int
        var end: Int
        var gain: Int { start - end }
        var milliseconds: Int?
        var partial: Bool
        var pit = false, caution = false, invalid = false
        var wing = false, penalty = false
        let rain: Bool
        var compound: Int32?

        var comparable: Bool {
            number > 1 && !partial && !pit && !caution && !invalid &&
            !wing && !penalty && compound != nil && milliseconds != nil
        }

        var notes: String {
            var labels = [String]()
            if partial { labels.append("Partial coverage") }
            if pit { labels.append("Pit lane") }
            if caution { labels.append("Caution") }
            if invalid { labels.append("Invalid lap") }
            if wing { labels.append("Wing damage") }
            if penalty { labels.append("Penalty") }
            if rain { labels.append("Rain") }
            if let compound, let tire = [16:"Soft",17:"Medium",18:"Hard",7:"Intermediate",8:"Wet"][Int(compound)] {
                labels.append(tire)
            }
            return labels.joined(separator:" · ")
        }

        mutating func update(_ r: Race, event: Int32, tire: Int32?) {
            pit = pit || r.pit != 0
            caution = caution || r.caution != 0 || r.red != 0
            invalid = invalid || r.invalidLap != 0
            wing = wing || event == WING
            penalty = penalty || event == TIME_PENALTY
            if rain != (r.rain != 0) || compound != tire { compound = nil }
        }
    }

    // One thing the engineer said, and what came of it. CallScore fills these in.
    struct Call: Codable, Equatable, Identifiable {
        enum State: String, Codable { case open, scored, void }
        let id: Int, lap: Int
        let about, move, text: String
        var followed: Bool? // Nil until decided, or when telemetry can't show it.
        var won = [Int](), lost = [Int]() // Car slots passed and lost to.
        var state = State.open
        var why: String? // Reason for no score.
        var at: Double?, done: Double? // Laps into the race when it was made and scored.
    }
    var calls: [Call]? // Missing from debriefs saved before calls were scored.

    private(set) var session: UInt64?
    private(set) var player: Int32?
    private(set) var laps: [Lap] = []
    private var current: Lap?
    private var lastSample: Double?
    private var result: Int32?
    private var terminalPosition: Int?
    var hasData: Bool { !laps.isEmpty || finished }
    var finished: Bool { result != nil }
    var title: String {
        let state: String
        switch result {
        case 3: state = "Finished"
        case 4: state = "Did not finish"
        case 5: state = "Disqualified"
        case 6: state = "Unclassified"
        case 7: state = "Retired"
        default: return "Recorded laps"
        }
        if result == 3, let terminalPosition { return "\(state) · P\(terminalPosition)" }
        return state
    }

    var highlights: [String] {
        var lines = [String]()
        if let gain = laps.max(by: { $0.gain < $1.gain }), gain.gain > 0 {
            lines.append("Biggest gain on L\(gain.number) · P\(gain.start) → P\(gain.end)")
        }
        if let loss = laps.min(by: { $0.gain < $1.gain }), loss.gain < 0 {
            lines.append("Biggest loss on L\(loss.number) · P\(loss.start) → P\(loss.end)")
        }
        let differences = laps.compactMap { lap in previousDelta(for:lap).map { (lap.number,$0) } }
        if let swing = differences.max(by: { abs($0.1) < abs($1.1) }), swing.1 != 0 {
            lines.append(String(format:"Largest clean lap change on L%d · %+.3fs",swing.0,Double(swing.1)/1000))
        }
        return lines
    }

    // Most pit lanes run past the timing line, so one stop can touch two laps.
    static func stops(in laps: [Lap]) -> [Lap] {
        laps.filter { lap in lap.pit && !laps.contains { $0.number == lap.number-1 && $0.pit } }
    }

    func best(for lap: Lap) -> Lap? {
        guard lap.comparable else { return nil }
        return laps.filter {
            $0.comparable && $0.rain == lap.rain && $0.compound == lap.compound
        }.min { ($0.milliseconds ?? Int.max) < ($1.milliseconds ?? Int.max) }
    }

    func delta(for lap: Lap) -> Int? {
        guard let time = lap.milliseconds, let reference = best(for:lap)?.milliseconds else { return nil }
        return time - reference
    }

    func previousDelta(for lap: Lap) -> Int? {
        guard lap.comparable, let time = lap.milliseconds,
              let previous = laps.first(where: { $0.number == lap.number-1 }),
              previous.comparable, previous.rain == lap.rain, previous.compound == lap.compound,
              let previousTime = previous.milliseconds else { return nil }
        return time - previousTime
    }

    // Discard the in-progress lap on a break in coverage. Keep completed laps
    // until a new race starts. The first sample back has no known lap start.
    mutating func interrupt() {
        current = nil
        lastSample = nil
    }

    mutating func observe(_ state: Race, packet: Int, event: Int32, at time: Double) {
        guard [1,2,3,7,10].contains(packet) else { return }
        var r = state
        if session != r.uid || player != r.player {
            guard packet == 2, r.race != 0, r.active != 0, fresh(&r,1,time) != 0 else { return }
            self = Debrief()
            session = r.uid
            player = r.player
        }
        if packet == 3 && event == CANCEL_CALL && r.red == 0 {
            // A flashback may rewind inside this lap or into an earlier lap.
            interrupt()
            return
        }
        guard !finished else { return }
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0,
              r.race != 0, r.paused == 0, r.caution != 3 else {
            interrupt()
            return
        }
        let number = Int(r.lap), position = Int(r.pos)
        let positionOK = (1...Int(MAX_CARS)).contains(position)
        let terminal = packet == 2 && (3...7).contains(r.resultStatus)
        if terminal {
            result = r.resultStatus
            terminalPosition = positionOK ? position : nil
        }
        guard (r.active != 0 || terminal), positionOK,
              number > 0, number <= Int(r.total)+1 else {
            interrupt()
            return
        }

        let tire = fresh(&r,7,time) != 0 && [7,8,16,17,18].contains(r.compound) ? r.compound : nil
        guard packet == 2 else {
            current?.update(r,event:event,tire:tire)
            return
        }
        if let lastSample, time < lastSample || time-lastSample >= 3 { interrupt() }
        self.lastSample = time
        if let latest = laps.last, latest.number >= number {
            laps.removeAll { $0.number >= number }
            current = nil
        }

        var crossed = false
        if var lap = current, lap.number != number {
            if number == lap.number+1 {
                crossed = true
                lap.end = position
                if r.lastMS > 0 && r.lastMS != UInt32.max { lap.milliseconds = Int(r.lastMS) }
                laps.append(lap)
            }
            current = nil
        }
        if terminal {
            // A finish without a lap increment may still show the penultimate
            // lap's time. Preserve the position change only.
            if var lap = current, result == 3 {
                lap.update(r,event:event,tire:tire)
                lap.end = position
                laps.append(lap)
            }
            interrupt()
            return
        }
        guard number <= Int(r.total) else { interrupt(); return }
        if current == nil {
            current = Lap(number:number,start:position,end:position,partial:!crossed,
                          rain:r.rain != 0,compound:tire)
        }
        current?.end = position
        current?.update(r,event:event,tire:tire)
    }
}

// One small local summary. Raw packets and speech stay out of the archive.
extension Debrief {
    private static let archiveKey = "Apex.lastDebrief.v1"

    static func loadLatest(from store: UserDefaults = .standard) -> Debrief {
        guard let data = store.data(forKey:archiveKey),
              var saved = try? JSONDecoder().decode(Debrief.self,from:data) else { return Debrief() }
        saved.interrupt()
        return saved
    }

    func saveLatest(to store: UserDefaults = .standard) {
        guard hasData else { store.removeObject(forKey:Self.archiveKey); return }
        var snapshot = self
        snapshot.interrupt()
        if let data = try? JSONEncoder().encode(snapshot) { store.set(data,forKey:Self.archiveKey) }
    }
}
