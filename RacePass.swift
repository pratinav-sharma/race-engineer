import Foundation

// Races driven before the season pass is needed. Each is remembered by its session,
// so reconnecting never uses up a second one and a started race is always finished.
struct FreeRaces: Codable, Equatable {
    static let limit = 3
    private(set) var sessions = [UInt64]()

    var left: Int { max(0,Self.limit-sessions.count) }
    func covers(_ session: UInt64) -> Bool { left > 0 || sessions.contains(session) }

    // A race counts once the engineer has covered half of its laps. The debrief only
    // records races, so practice, qualifying and a failed connection never get here.
    mutating func count(_ report: Debrief, of total: Int) -> Bool {
        guard left > 0, total > 0, let session = report.session, !sessions.contains(session),
              report.laps.count*2 >= total else { return false }
        sessions.append(session)
        return true
    }
}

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
