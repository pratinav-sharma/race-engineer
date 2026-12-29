import Foundation

// Races driven before the season pass is needed. Each is remembered by its session,
// so reconnecting never uses up a second one and a started race is always finished.
struct FreeRaces: Codable, Equatable {
    static let limit = 3
    private(set) var sessions = [UInt64]()
    // The latest session driven with a season pass. It stays open if the pass ends midway.
    private(set) var paid: UInt64?

    var left: Int { max(0,Self.limit-sessions.count) }
    func covers(_ session: UInt64) -> Bool { left > 0 || sessions.contains(session) || paid == session }

    mutating func pay(for session: UInt64) -> Bool {
        guard session != 0, paid != session else { return false }
        paid = session
        return true
    }

    // A race counts once the engineer has covered half of its laps. The debrief only
    // records races and keeps the last one through practice and qualifying, so it has
    // to belong to the session on track before the lap total means anything.
    mutating func count(_ report: Debrief, in session: UInt64, of total: Int) -> Bool {
        guard left > 0, total > 0, report.session == session, !sessions.contains(session), paid != session,
              report.laps.count*2 >= total else { return false }
        sessions.append(session)
        return true
    }
}

enum PassState { case unknown, needed, held }

struct PassPrices: Equatable {
    let yearly: String, monthly: String
    let saving: Int?

    init(yearly: String, monthly: String, yearlyCost: Decimal, monthlyCost: Decimal) {
        self.yearly = yearly
        self.monthly = monthly
        // Rounded down so that the claim is never too generous.
        let year = NSDecimalNumber(decimal:monthlyCost*12).doubleValue
        let cost = NSDecimalNumber(decimal:yearlyCost).doubleValue
        let percent = year > 0 ? Int((1-cost/year)*100) : 0
        saving = percent > 0 ? percent : nil
    }
}
