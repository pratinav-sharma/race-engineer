import Foundation

struct PitReply {
    let asked: Double
    let topic: StrategyTopic
    let situation: RaceSituation

    func accepts(_ current: RaceSituation, at time: Double) -> Bool {
        time >= asked && time-asked < 15 && situation.session == current.session &&
        situation.driver == current.driver && situation.lap == current.lap &&
        !current.inPit && !current.caution && !current.rain &&
        (topic == .traffic || (topic == .undercut && situation.frontCar == current.frontCar))
    }
}

// Only parse a bare duration while the engineer is waiting for one.
// Work on whole utterances. Reject ranges, negative figures and incidental numbers.
enum PitDuration {
    static func seconds(_ input: String) -> (value: Int, explicit: Bool)? {
        let raw = input.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.hasPrefix(".") else { return nil }
        var words = raw.trimmingCharacters(in:CharacterSet(charactersIn:"!?."))
            .split { $0.isWhitespace || $0 == "," }.map(String.init)
        if words.first == "hey" { words.removeFirst() }
        if words.first == "engineer" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        let explicit = words.starts(with:["pit","loss"])
        if explicit {
            words.removeFirst(2)
            if words.first == "is" { words.removeFirst() }
        }
        if words.last == "seconds" || words.last == "second" { words.removeLast() }
        let text = words.joined(separator:" ")
        let small = ["zero","one","two","three","four","five","six","seven","eight","nine",
                     "ten","eleven","twelve","thirteen","fourteen","fifteen","sixteen",
                     "seventeen","eighteen","nineteen"]
        let tens = ["twenty","thirty","forty","fifty","sixty","seventy","eighty","ninety"]
        let number: Int
        if text.allSatisfy(\.isNumber), let n = Int(text) {
            number = n
        } else if let n = small.firstIndex(of:text) {
            number = n
        } else {
            let parts = text.replacingOccurrences(of:"-",with:" ").components(separatedBy:" ")
            guard let first = parts.first, let i = tens.firstIndex(of:first), parts.count <= 2 else { return nil }
            number = (i+2)*10 + (parts.count == 1 ? 0 : small.firstIndex(of:parts[1]) ?? 0)
            if parts.count == 2 {
                guard let units = small.firstIndex(of:parts[1]), (1...9).contains(units) else { return nil }
            }
        }
        guard (5...90).contains(number) else { return nil }
        return (number,explicit)
    }
}

enum FollowUp: Equatable {
    case again, earlier, other, changes, recap
}

// Only typed topics and their telemetry are kept. Re-evaluate instructions
// against the live car, never replay a stale attack or stop command.
struct Conversation {
    enum Subject: Equatable {
        case strategy(StrategyTopic), reading(Int32)
    }
    enum Reply: Equatable {
        case refresh(Subject), say(String)
    }
    private struct Turn {
        let subject: Subject
        let state: RaceSituation
        let move: Advice.Move?
        let stamp: Double
    }
    private var turns: [Turn] = []

    private func recent(_ state: RaceSituation, _ time: Double) -> [Turn] {
        turns.filter {
            time >= $0.stamp && time-$0.stamp < 180 && $0.state.session == state.session &&
            $0.state.driver == state.driver && $0.state.lap <= state.lap && state.lap-$0.state.lap <= 1
        }
    }

    mutating func remember(_ subject: Subject, state: RaceSituation, move: Advice.Move? = nil, at time: Double) {
        turns = recent(state,time)
        if turns.last?.subject == subject { turns.removeLast() }
        turns.append(Turn(subject:subject,state:state,move:move,stamp:time))
        if turns.count > 4 { turns.removeFirst() }
    }

    func reply(_ follow: FollowUp, current: RaceSituation, at time: Double) -> Reply {
        let available = recent(current,time)
        guard let last = available.last else { return .say("Which race question should I revisit?") }
        let old = last.state
        switch follow {
        case .again: return .refresh(last.subject)
        case .earlier:
            guard let prior = available.dropLast().last else { return .say("Which earlier topic?") }
            return .refresh(prior.subject)
        case .other:
            switch last.subject {
            case .strategy(.undercut): return .refresh(.strategy(.overcut))
            case .strategy(.overcut): return .refresh(.strategy(.undercut))
            case .strategy(.trendAhead): return .refresh(.strategy(.trendBehind))
            case .strategy(.trendBehind): return .refresh(.strategy(.trendAhead))
            case .strategy(.tires), .reading(Int32(REQUEST_TYRES)): return .refresh(.strategy(.finish))
            case .strategy(.stop), .reading(Int32(REQUEST_PLAN)): return .refresh(.strategy(.traffic))
            default: return .say("Which alternative should I check?")
            }
        case .recap:
            guard let turn = available.last(where: {
                ($0.subject == .strategy(.battle) || $0.subject == .strategy(.energy)) &&
                $0.move != nil && $0.move != .clarify
            }) else {
                return .say("No recent strategy call.")
            }
            let prefix = "On lap \(turn.state.lap), "
            switch turn.move {
            case .attack: return .say(prefix + "we favored attacking.")
            case .defend, .protect: return .say(prefix + "we favored protecting position.")
            case .recharge: return .say(prefix + "we favored saving battery.")
            case .hold: return .say(prefix + "we favored holding position.")
            default: return .refresh(turn.subject)
            }
        case .changes:
            if current.position != old.position {
                return .say("We moved from P \(old.position) to P \(current.position).")
            }
            if let before = old.wing, let now = current.wing, now != before {
                return .say("Wing damage changed from \(before) to \(now) percent.")
            }
            if let target = current.planned, target != old.planned {
                return .say("\(current.ownPlan ? "Planned stop" : "Game target") now lap \(target).")
            }
            if old.planned != nil && current.planned == nil {
                return .say(current.noMoreStops ? "No more stops planned." : "The pit window is no longer confirmed.")
            }
            let rear = last.subject == .strategy(.trendBehind)
            let slot = rear ? old.rearCar : old.frontCar
            if slot != 0, slot == (rear ? current.rearCar : current.frontCar),
               let before = rear ? old.behind : old.ahead, let now = rear ? current.behind : current.ahead,
               abs(now-before) >= 150 {
                let side = rear ? "Rear" : "Front"
                let motion = now < before ? "closed" : "opened"
                return .say(String(format:"%@ gap %@ by %.1f seconds.",side,motion,Double(abs(now-before))/1000))
            }
            if let before = old.charge, let now = current.charge, abs(now-before) >= 2 {
                return .say("Battery went from \(before) to \(now) percent.")
            }
            if let before = old.wear, let now = current.wear, before != now {
                return .say("Worst wear went from \(before) to \(now) percent.")
            }
            return .say("No clear change in comparable readings.")
        }
    }
}
