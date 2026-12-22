@main struct CommandTests {
    static func main() {
        let examples: [(String, RadioIntent)] = [
            ("What’s the gap behind?", .ask(.gaps)), ("tyre wear", .ask(.tyres)),
            ("pit plan", .ask(.plan)), ("E.R.S.", .ask(.battery)),
            ("last lap", .ask(.pace)), ("front wing", .ask(.damage)),
            ("status", .ask(.status)), ("let me drive", .quiet),
            ("normal radio", .resume), ("you're talking too much", .quiet)
        ]
        for (phrase,intent) in examples {
            precondition(RadioIntent.parse(phrase,requireEngineer:false) == intent)
            precondition(RadioIntent.parse(phrase,requireEngineer:true) == nil)
            precondition(RadioIntent.parse("Hey Engineer, " + phrase + " please",requireEngineer:true) == intent)
        }
        for phrase in ["", "stop", "time", "the driver behind is approaching", "box box", "can I make it on these tires"] {
            precondition(RadioIntent.parse(phrase,requireEngineer:false) == nil)
        }
        precondition(RadioIntent.parse("stop listening",requireEngineer:true) == .micOff)
        precondition(RadioIntent.parse("engineer",requireEngineer:true) == .wake)
        print("Hands-free phrase checks passed.")
    }
}
