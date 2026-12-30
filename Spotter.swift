import Foundation

// Says when a car is alongside and which side it is on. Seconds late is worse than silent,
// so calls are two words, start before the cars overlap, and never queue behind a long one.
struct Spotter {
    enum Side: Equatable { case none, left, right, both }
    enum Call: String, CaseIterable {
        case left = "Car left.", right = "Car right.", both = "Both sides."
        case stillLeft = "Still left.", stillRight = "Still right.", clear = "Clear."
        // News of a car may pause the engineer. The rest waits its turn.
        var urgent: Bool { self == .left || self == .right || self == .both }
    }

    // Metres between car centres. An F1 car is about 5.5 long and 2 wide.
    private static let overlap = 5.5, apart = 6.3
    // Once a side is called it takes more to clear it, so a car at the edge isn't called over and over.
    private static let inside = 1.2, wide = 7.0, insideHeld = 0.8, wideHeld = 8.5
    // The time a call takes to be heard, so a closing car is called that much sooner.
    private static let lead = 0.3, longestLead = 3.0, expected = 9.0
    private static let leadAgain = 3.0 // After a clear, wait for a real overlap this long.
    private static let tooFast = 20.0 // Metres a second. Gone before the words are out.
    private static let slowest = 8.0
    private static let clearAfter = 0.35, reminder = 5.0, patience = 2.0

    private struct Flank {
        var since: Double? // When a car first showed here. Two packets must agree.
        var seen = -1.0
        var active = false
        var arrived = false // Really alongside, not just about to be.
        var cleared = -100.0

        mutating func note(entering: Bool, holding: Bool, at time: Double) {
            if active {
                if holding { seen = time } else if time-seen >= Spotter.clearAfter { self = Flank(cleared:time) }
            } else if !entering {
                since = nil
            } else if let since, time > since {
                active = true
                seen = time
            } else {
                since = time
            }
        }
    }

    private var left = Flank(), right = Flank()
    private var said = Side.none
    private var spoke = 0.0, waiting: Double?
    private var updated = 0.0
    private(set) var near = false // Close enough that a call may be needed soon.
    var side: Side { left.active ? (right.active ? .both : .left) : right.active ? .right : .none }

    // Motion comes in every frame. A gap means the picture is out of date.
    mutating func expire(at time: Double) {
        if time-updated > 0.5, near || side != .none { self = Spotter() }
    }

    // `busy` is true while the engineer is speaking.
    mutating func observe(_ state: Race, busy: Bool, at time: Double) -> Call? {
        var r = state
        guard fresh(&r,1,time) != 0, fresh(&r,2,time) != 0, r.race != 0, r.active != 0, r.paused == 0, r.red == 0,
              r.caution == 0, r.pit == 0, Double(r.rolling) >= Self.slowest else {
            self = Spotter()
            return nil
        }
        updated = time
        near = false
        var entering = (left:false,right:false), holding = (left:false,right:false)
        for slot in 0..<Int32(MAX_CARS) where slot != r.player {
            let other = nearAt(&r,slot), car = carAt(&r,slot)
            guard other.usable != 0, car.active != 0, car.pit == 0 else { continue }
            let along = Double(other.along), across = Double(other.across), closing = Double(other.closing)
            guard abs(along) < 40 else { continue }
            near = true
            let flank = across < 0 ? left : right
            guard abs(across) >= (flank.active ? Self.insideHeld : Self.inside),
                  abs(across) <= (flank.active ? Self.wideHeld : Self.wide) else { continue }
            let approaching = along*closing < 0 && time-flank.cleared >= Self.leadAgain
            let gap = abs(along)-(approaching ? min(abs(closing)*Self.lead,Self.longestLead) : 0)
            let enters = gap < Self.overlap && abs(closing) < Self.tooFast
            let holds = enters || abs(along) < (flank.arrived ? Self.apart : Self.expected)
            let level = abs(along) < Self.overlap
            if across < 0 {
                entering.left = entering.left || enters
                holding.left = holding.left || holds
                left.arrived = left.arrived || (left.active && level)
            } else {
                entering.right = entering.right || enters
                holding.right = holding.right || holds
                right.arrived = right.arrived || (right.active && level)
            }
        }
        left.note(entering:entering.left,holding:holding.left,at:time)
        right.note(entering:entering.right,holding:holding.right,at:time)
        return speak(busy:busy,at:time)
    }

    private mutating func speak(busy: Bool, at time: Double) -> Call? {
        let now = side
        let call: Call
        switch (said,now) {
        case (.none,.none): return nil
        case (_,.none): call = .clear
        case (.left,.left), (.right,.right), (.both,.both):
            waiting = nil
            guard time-spoke >= Self.reminder else { return nil }
            call = now == .left ? .stillLeft : now == .right ? .stillRight : .both
        case (_,.both): call = .both
        case (.both,.left): call = .stillLeft
        case (.both,.right): call = .stillRight
        case (_,.left): call = .left
        case (_,.right): call = .right
        }
        if busy, !call.urgent || said == now {
            // Old news is dropped. The screen has shown it all along.
            let start = waiting ?? time
            waiting = start
            if said != now, time-start >= Self.patience { said = now; waiting = nil }
            return nil
        }
        said = now
        spoke = time
        waiting = nil
        return call
    }
}
