import Foundation

struct PitAssessment: Equatable {
    static let lossQuestion = "How many seconds do you lose in the pits?"
    let summary, call, reason: String
    let undercutCall, overcutCall, trafficCall: String
    let undercutReason, overcutReason, trafficReason: String
}

extension Race {
    // Our plan runs to the finish on this set, past the usual 65% planning point if need be.
    var staysOut: Bool { ownPlan != 0 && ownStops == 0 && ownWorn == 0 }
    // Tires for the next stop in our own plan, ready to follow "box this lap".
    var planTires: String {
        ownPlan == 0 ? "" : ownCompound == 16 ? " for softs" : ownCompound == 17 ? " for mediums" : ownCompound == 18 ? " for hards" : ""
    }
}

struct PitStrategy {
    // Crossing the timing line briefly puts the car ahead on the next lap.
    // Keep the slot through that split, but only compare matching lap numbers.
    private struct Battle: Equatable {
        let session: UInt64
        let driver, position, rival, stops, rivalStops: Int32

        init(_ r: Race) {
            session = r.uid
            driver = r.player
            position = r.pos
            rival = r.rivalCar
            stops = r.stops
            rivalStops = r.rivalStops
        }
    }

    private var battle: Battle?
    private var lap: Int32 = 0
    private var lastSeen = 0.0
    private var sawStart = false
    private var dirty = Set<Int32>()
    private var differences = [Int]() // Player minus rival in ms. Positive means slower.

    private static func green(_ state: Race, _ time: Double) -> Bool {
        var r = state
        return fresh(&r,1,time) != 0 && fresh(&r,2,time) != 0 && time-r.seen.2 < 1 &&
            r.race != 0 && r.active != 0 && r.paused == 0 && r.caution == 0 &&
            r.red == 0 && r.pit == 0 && r.rain == 0 && (1...Int32(MAX_CARS)).contains(r.pos) &&
            r.lap > 0 && r.lap < r.total
    }

    mutating func observe(_ r: Race, packet: Int, event: Int32, at time: Double) {
        guard event != CANCEL_CALL, event != WING, Self.green(r,time) else {
            self = PitStrategy()
            return
        }
        guard packet == 2 else { return }
        guard r.pos > 1, (1...Int32(MAX_CARS)).contains(r.rivalCar),
              r.rivalLap == r.lap || r.rivalLap == r.lap+1 else {
            self = PitStrategy()
            return
        }

        let pair = Battle(r)
        if pair != battle || time < lastSeen || time-lastSeen >= 1 || r.lap < lap || r.lap > lap+1 {
            self = PitStrategy()
            battle = pair
            lap = r.lap
        }
        lastSeen = time
        // The validity flags describe laps in progress, including the rival's
        // new lap while we are still finishing ours.
        if r.invalidLap != 0 { dirty.insert(r.lap) }
        if r.rivalInvalid != 0 { dirty.insert(r.rivalLap) }

        if r.lap > lap {
            if sawStart, !dirty.contains(lap), r.rivalLap == r.lap,
               (20_000...600_000).contains(r.lastMS), (20_000...600_000).contains(r.rivalLastMS) {
                differences.append(Int(r.lastMS)-Int(r.rivalLastMS))
                if differences.count > 2 { differences.removeFirst() }
            } else {
                differences.removeAll()
            }
            dirty.remove(lap)
            lap = r.lap
            sawStart = r.rivalLap == lap
        }
    }

    private struct Response {
        let call, reason: String
        init(_ call: String, _ reason: String) { self.call = call; self.reason = reason }
    }

    private enum Traffic { case unknown, close, space }
    private static func seconds(_ ms: Int32) -> String { String(format:"%.1f", Double(ms)/1000) }

    func assess(_ state: Race, at time: Double, lapsLeft: Int?) -> PitAssessment? {
        var r = state
        guard Self.green(r,time) else { return nil }
        let planned = windowOK(&r,time) != 0
        let when = r.ideal == r.lap ? "this lap" : r.ideal == r.lap+1 ? "next lap" : "lap \(r.ideal)"
        // Our own race plan has already weighed wear against the finish.
        let own = r.ownPlan != 0, source = own ? "Our plan" : "Game plan"
        let tires = own ? r.planTires : ""
        let gameRank = planned && (r.pos...Int32(MAX_CARS)).contains(r.rejoin) ? "Game estimates P\(r.rejoin) for its planned stop." : ""
        let projection = (r.pos...Int32(MAX_CARS)).contains(r.trafficPosition) && (5000...90000).contains(r.pitLossMS)
        let traffic: Traffic
        let rejoin: Response
        let summary: String
        if projection {
            let rank = "P\(r.trafficPosition)"
            let front = r.trafficAheadMS, rear = r.trafficBehindMS
            // A missing neighbor never counts as open track. Either visible
            // neighbor can still establish that the rejoin would be tight.
            if (0...2000).contains(front) || (0...2000).contains(rear) { traffic = .close }
            else if front > 2000 && rear > 2000 { traffic = .space }
            else { traffic = .unknown }
            let detail = traffic == .close ? "Tight rejoin." : traffic == .space ? "Space both sides." : "Traffic uncertain."
            let ahead = front >= 0 ? "\(Self.seconds(front))s ahead" : "front gap unknown"
            let behind = rear >= 0 ? "\(Self.seconds(rear))s behind" : "rear gap unknown"
            summary = "Stop now ≈ \(rank) · \(detail)"
            rejoin = Response("Estimate \(rank) if we box now. \(detail)",
                "Your \(Self.seconds(r.pitLossMS))s pit loss against current gaps. \(ahead), \(behind). Other stops can change this.")
        } else {
            traffic = .unknown
            summary = gameRank.isEmpty ? "No rejoin estimate" : "Game rejoin ≈ P\(r.rejoin)"
            let missing = r.pitLossMS == 0
            let why = missing ? "Need pit loss for a stop now." : "Missing intervals behind us for a stop now."
            rejoin = Response(missing ? PitAssessment.lossQuestion : "Incomplete gaps. Rejoin uncertain.",
                              [gameRank,why].filter { !$0.isEmpty }.joined(separator:" "))
        }

        func result(_ plan: Response, _ under: Response, _ over: Response) -> PitAssessment {
            PitAssessment(summary:summary,call:plan.call,reason:plan.reason,
                undercutCall:under.call,overcutCall:over.call,trafficCall:rejoin.call,
                undercutReason:under.reason,overcutReason:over.reason,trafficReason:rejoin.reason)
        }
        guard planned else {
            if own, r.ownStops == 0 {
                let done = Response("No more stops planned.","Our plan reaches the finish on these tires.")
                return result(done,done,done)
            }
            let missing = Response("What lap does the game suggest?","No confirmed game window for a strategy change.")
            return result(missing,missing,missing)
        }

        let plan: Response
        let toStop = Int(r.ideal-r.lap)+1 // Include the remaining fraction of this lap conservatively.
        if !own, let lapsLeft, lapsLeft < toStop {
            plan = Response("Review the stop. Wear target may come first.",
                            "Game plan \(when). Estimated \(lapsLeft) full laps to 65% wear. Current lap counted in full.")
        } else if traffic == .close && r.ideal == r.lap {
            plan = Response("Planned stop this lap\(tires). Expect traffic.",
                            "A projected neighbor is within two seconds. \(rejoin.reason)")
        } else {
            plan = Response("Planned stop \(when)\(tires).", [source+".",gameRank.isEmpty && !own ? "No game rejoin estimate." : gameRank].filter { !$0.isEmpty }.joined(separator:" "))
        }
        func uncertain(_ call: String, _ reason: String) -> PitAssessment {
            let answer = Response(call,reason)
            return result(plan,answer,answer)
        }
        guard r.pos > 1 else { return uncertain("You're leading.","No car ahead to target.") }
        guard r.aheadCar != 0, r.rivalCar == r.aheadCar, r.rivalLap == r.lap, r.gap > 0 else {
            return uncertain("No comparable car ahead.","Need the same active rival on our lap outside the pits.")
        }
        guard r.gap <= 2000 else {
            return uncertain("Outside our close battle range.","Gap \(Self.seconds(r.gap))s. We only screen rivals within two seconds.")
        }
        guard r.ideal <= r.lap+1 else {
            return uncertain("Reassess near the pit window.","\(source) is \(when). Current gaps may change before then.")
        }
        guard fresh(&r,10,time) != 0, max(r.leftWing,r.rightWing) < 10 else {
            return uncertain("Check the wing first.","Need fresh damage readings and under 10% front wing damage.")
        }
        guard let lapsLeft else {
            return uncertain("Need a tire trend first.","No reliable estimate to the 65% wear review point.")
        }
        guard lapsLeft >= 1 && r.wear < 65 else {
            return uncertain("Review tire wear first.","Too close to the wear review point to plan a tactical extension.")
        }
        guard battle == Battle(r), lap == r.lap, time >= lastSeen, time-lastSeen < 1,
              differences.count == 2, !dirty.contains(lap), r.invalidLap == 0, r.rivalInvalid == 0 else {
            return uncertain("Need two clean laps against this car.","Only full green laps with the same rival and unchanged stop counts qualify.")
        }

        let losing = differences.allSatisfy { $0 >= 200 }
        let gaining = differences.allSatisfy { $0 <= -200 }
        let under: Response
        if traffic == .close {
            under = Response("Undercut risky. Traffic on exit.","A neighbor is projected within two seconds. \(rejoin.reason)")
        } else if !losing {
            under = Response("No clear undercut case.","We haven't lost two tenths or more on both laps. Fresh tire gain is unknown.")
        } else if traffic == .unknown {
            under = rejoin
        } else {
            under = Response("Consider the undercut if they stay out.",
                             "We lost at least two tenths twice. Projected gaps exceed two seconds. Out-lap pace is unknown.")
        }
        let over: Response
        if r.latest <= r.lap || r.latest >= r.total || r.lap+1 >= r.total {
            over = Response("No confirmed room to extend.","Need a valid pit window covering a stop next lap.")
        } else if lapsLeft < 2 {
            over = Response("Too little tire margin to extend.","Covering this lap and the next could take us above 65% wear.")
        } else if !gaining {
            over = Response("No clear overcut case.","We haven't gained two tenths or more on both laps.")
        } else {
            over = Response("Consider one more lap if they pit first.",
                            "We gained at least two tenths twice. Tires and window allow a review next lap. Their out-lap pace is unknown.")
        }
        return result(plan,under,over)
    }
}
