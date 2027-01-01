import Foundation

// Measures the iPhone's own language model on this Mac against the question lists. Run from the repository:
// xcrun swiftc -parse-as-library -import-objc-header Race.h Stint.swift PitStrategy.swift Conversation.swift Strategy.swift \
//   Questions.swift Commands.swift TalkButton.swift QuestionReader.swift tools/ReaderBench.swift Race.o -o /tmp/ReaderBench
@main struct ReaderBench {
    @MainActor static func main() async throws {
        guard let reader = QuestionReaders.best() else { print("No model on this system."); return }
        if let problem = reader.problem { print("Model off: \(problem)"); return }
        reader.prepare()
        try await Task.sleep(for:.seconds(2))
        // The last list scored 31 of 38 before anything was tuned on it. To measure new questions fairly, write a new list.
        for file in ["questions.tsv","questions-unseen.tsv","questions-final.tsv"] {
            let rows = try String(contentsOfFile:file,encoding:.utf8).split(separator:"\n").map { $0.split(separator:"\t").map(String.init) }
            var right = 0, rules = 0, times = [Double]()
            for row in rows {
                let start = Date()
                let got = await reader.read(row[0],after:nil)
                times.append(Date().timeIntervalSince(start))
                if (RaceQuery.rules(row[0])?.topic.rawValue ?? "unclear") == row[1] { rules += 1 }
                // The car only matters where the answer depends on it.
                let carMatters = ["gap","closing","rivalPace"].contains(row[1])
                let ok = got.map { $0.topic.rawValue == row[1] && (!carMatters || $0.car.rawValue == row[2]) && $0.why == (row[3] == "yes") } ?? false
                if ok { right += 1 } else { print("WRONG  \(row[0]) -> \(got.map { "\($0.topic.rawValue) \($0.car.rawValue) \($0.why)" } ?? "nil"), wanted \(row[1]) \(row[2]) \(row[3])") }
                try await Task.sleep(for:.milliseconds(150)) // Room to prepare the next one, as in a race.
            }
            let sorted = times.sorted()
            print(String(format:"%@: model %d of %d, word rules %d. Median %.2f s, 90%% within %.2f s, slowest %.2f s.",file,right,rows.count,rules,
                         sorted[sorted.count/2],sorted[sorted.count*9/10],sorted.last!))
        }
    }
}
