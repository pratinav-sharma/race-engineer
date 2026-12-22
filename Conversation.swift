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
