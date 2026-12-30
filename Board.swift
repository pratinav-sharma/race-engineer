import Foundation

// Display values for the current moment. Blank or dashed when a reading is stale.
struct Board {
    var connected = false
    var position = "—", lap = "—", speed = "—", last = "—", best = "—"
    var ahead = "—", behind = "—", battery = "—", drs = "—", wingLabel = "DRS", overtake = "", fuel = "—"
    var fuelLow = false
    var front = "—", rear = "—", compound = "Tires", wing = "—"
    var flag = "", penalty = "", plan = "No confirmed pit window"
    init() {}
    // Structured readings for the race screen and the strategy timeline.
    var session: UInt64 = 0
    var season = 0
    var staysOut = false
    var ownPlan = false, planTires = "" // Our plan sets the stop, and the tires for it.
    var lapNumber = 0, total = 0, place = 0, stopLap = 0, lastStopLap = 0
    var aheadTrend: GapChange?, behindTrend: GapChange?
    var wear: [Int]? // Front left, front right, rear left, rear right.
    var tireName = "", tireAge = 0, wingLeft = 0, wingRight = 0, penaltySeconds = 0
    var caution = 0, returning = false, red = false, rain = false
    var weather = 0, forecast = [Forecast]() // Minutes from now, in order.
    var paused = false, inPit = false, racing = false, finished = false

    init(_ input: Race, _ time: Double, trends changes: (ahead: GapChange?, behind: GapChange?)) {
        aheadTrend = changes.ahead
        behindTrend = changes.behind
        var r = input
        let session = fresh(&r,1,time) != 0
        let status = fresh(&r,7,time) != 0
        let telemetry = fresh(&r,6,time) != 0
        connected = fresh(&r,2,time) != 0
        if connected {
            self.session = r.uid
            season = Int(r.format)
            lapNumber = Int(r.lap)
            inPit = r.pit != 0
            finished = r.resultStatus == 3
            penaltySeconds = r.penalty > 0 && r.penalty < 255 ? Int(r.penalty) : 0
            if r.pos > 0 && r.pos <= Int32(MAX_CARS) { place = Int(r.pos) }
            if r.pos > 0 && r.pos <= Int32(MAX_CARS) { position = "P\(r.pos)" }
            lap = session && r.total > 0 ? "\(r.lap) / \(r.total)" : "\(r.lap)"
            if r.gap > 0 { ahead = String(format:"%.3f", Double(r.gap)/1000) }
            if r.behind > 0 { behind = String(format:"%.3f", Double(r.behind)/1000) }
            if r.penalty > 0 && r.penalty < 255 { penalty = "+\(r.penalty)s time penalties" }
            last = Self.clock(r.lastMS)
            if r.pit != 0 { flag = "In pit lane" }
        }
        if fresh(&r,11,time) != 0 { best = Self.clock(r.bestMS) }
        if session {
            total = Int(r.total)
            racing = r.race != 0
            caution = Int(r.caution)
            returning = r.returning == 1
            red = r.red != 0
            rain = r.rain != 0
            paused = r.paused != 0
            weather = Int(r.weather)
            forecast = (0..<max(0,r.forecasts)).map { forecastAt(&r,$0) }.sorted { $0.minutes < $1.minutes }
            if r.rain != 0 { flag = "Rain" }
            if r.caution == 1 { flag = r.returning == 1 ? "Safety car coming in" : "Safety car" }
            if r.caution == 2 { flag = r.returning == 1 ? "VSC ending" : "Virtual safety car" }
            if r.caution == 3 { flag = "Formation lap" }
            if r.paused != 0 { flag = "Paused or spectating" }
            if r.red != 0 { flag = "Red flag" }
        }
        staysOut = r.staysOut
        if windowOK(&r,time) != 0 {
            stopLap = Int(r.ideal)
            lastStopLap = Int(max(r.ideal,r.latest))
            ownPlan = r.ownPlan != 0
            planTires = r.planTires
            plan = "\(ownPlan ? "Our" : "Game") pit plan   L\(r.ideal)"
            if (1...Int32(MAX_CARS)).contains(r.rejoin) { plan += "   ·   Est. P\(r.rejoin)" }
        }
        if telemetry { speed = "\(r.speed)" }
        if status {
            let names = [16:"Soft",17:"Medium",18:"Hard",7:"Intermediate",8:"Wet"]
            if let name = names[Int(r.compound)] {
                compound = "\(name)  ·  \(r.age) laps"
                tireName = name
                tireAge = Int(r.age)
            }
            battery = session && modernF1(&r) != 0 && r.energy <= 4000000
                ? String(format:"≈%.0f%%",Double(r.energy)/40000)
                : String(format:"%.2f MJ",Double(r.energy)/1e6)
            fuel = String(format:"%+.2f",Double(r.fuel))
            drs = r.allowed != 0 ? "Allowed" : "Off"
        }
        if telemetry && r.drs != 0 { drs = "Open" }
        // 2026 cars replace DRS with active aero and overtake mode.
        if fresh(&r,16,time) != 0 && r.rules26 != 0 {
            wingLabel = "Aero"
            drs = r.aeroStraight != 0 ? "Straight" : r.aeroAllowed != 0 ? "Allowed" : "Corner"
            overtake = r.overtakeActive != 0 ? "Active" : r.overtakeAllowed != 0 ? "Available" :
                r.overtakeIn > 0 ? "In \(r.overtakeIn) m" : "Off"
        }
        if fresh(&r,10,time) != 0 {
            let w = r.tyres, t = r.temp
            front = "\(w.2)%   /   \(w.3)%"
            rear = "\(w.0)%   /   \(w.1)%"
            if telemetry {
                front += "     \(t.2)° / \(t.3)°"
                rear += "     \(t.0)° / \(t.1)°"
            }
            wear = [Int(w.2),Int(w.3),Int(w.0),Int(w.1)]
            wingLeft = Int(r.leftWing)
            wingRight = Int(r.rightWing)
            wing = "\(r.leftWing)%   /   \(r.rightWing)%"
        }
    }
    static func clock(_ raw: UInt32) -> String {
        guard raw > 0 && raw != UInt32.max else { return "—" }
        let ms = Int(raw)
        return String(format:"%d:%02d.%03d", ms/60000, (ms/1000)%60, ms%1000)
    }
}
