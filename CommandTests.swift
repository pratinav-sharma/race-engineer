@main struct CommandTests {
    static func main() {
        // The spotter can speak over a question.
        for phrase in ["Car left. What’s the gap?","what’s the car right gap","what’s the gap still left clear"] {
            precondition(RadioIntent.parse(phrase,requireEngineer:false) == .ask(.gaps),phrase)
        }
        precondition(RadioIntent.parse("Both sides.",requireEngineer:false) == nil)
        let examples: [(String, RadioIntent)] = [
            ("What’s the gap behind?", .race(RaceQuery(.gap,.behind))), ("How far ahead is he?", .race(RaceQuery(.gap,.ahead))), ("tyre wear", .ask(.tyres)),
            ("pit plan", .ask(.plan)), ("E.R.S.", .ask(.battery)),
            ("last lap", .ask(.pace)), ("front wing", .ask(.damage)),
            ("fuel", .strategy(.fuel,"fuel")), ("How’s my fuel?", .strategy(.fuel,"how s my fuel")),
            ("Do I need to save fuel?", .strategy(.fuel,"do i need to save fuel")),
            ("Do we have enough fuel to finish?", .strategy(.fuel,"do we have enough fuel to finish")),
            ("status", .ask(.status)), ("Do I have overtake?", .ask(.overtake)),
            ("overtake mode", .ask(.overtake)), ("Should I overtake?", .strategy(.energy,"should i overtake")), ("let me drive", .quiet),
            ("normal radio", .resume), ("protect position", .goal(.protect)),
            ("Should I push?", .strategy(.battle,"should i push")),
            ("Can I make it on these tires?", .strategy(.finish,"can i make it on these tires")),
            ("One stop or two?", .strategy(.racePlan,"one stop or two")), ("One stop or two stops?", .strategy(.racePlan,"one stop or two stops")),
            ("How many stops do we need?", .strategy(.racePlan,"how many stops do we need")), ("How many stops?", .strategy(.racePlan,"how many stops")),
            ("Tire life", .strategy(.tires,"tire life")),
            ("Will my tyres reach the finish?", .strategy(.finish,"will my tyres reach the finish")),
            ("What about now?", .follow(.again)), ("What did we decide?", .follow(.recap)),
            ("And the other one?", .follow(.other)), ("Previous question", .follow(.earlier)),
            ("What’s changed?", .follow(.changes)),
            ("Undercut", .strategy(.undercut,"undercut")),
            ("Can we try the over cut?", .strategy(.overcut,"can we try the over cut")),
            ("Where would we rejoin?", .strategy(.traffic,"where would we rejoin")),
            ("Pit loss is twenty-two seconds", .pitLoss(22,explicit:true)),
            ("22 seconds", .pitLoss(22,explicit:false)),
            ("Twenty one", .pitLoss(21,explicit:false)),
            ("Should we box now?", .strategy(.stop,"should we box now")),
            ("What tyres is he on?", .strategy(.rivals,"what tyres is he on")),
            ("Is it going to rain?", .strategy(.rain,"is it going to rain")), ("Weather", .strategy(.rain,"weather")),
            ("Should we go to inters?", .strategy(.rain,"should we go to inters")),
            ("Should we box for slicks?", .strategy(.rain,"should we box for slicks")),
            ("What if there’s a safety car?", .strategy(.safetyCar,"what if there s a safety car")),
            ("Should we pit under the safety car?", .strategy(.safetyCar,"should we pit under the safety car")),
            ("Am I catching him?", .strategy(.trendAhead,"am i catching him")),
            ("Is the car behind closing?", .strategy(.trendBehind,"is the car behind closing")),
            ("Am I pulling away?", .strategy(.trendBehind,"am i pulling away")),
            ("Why?", .strategy(.explain,"why")), ("you're talking too much", .quiet)
        ]
        for (phrase,intent) in examples {
            precondition(RadioIntent.parse(phrase,requireEngineer:false) == intent, phrase)
            precondition(RadioIntent.parse(phrase,requireEngineer:true) == nil)
            precondition(RadioIntent.parse("Hey Engineer, " + phrase + " please",requireEngineer:true) == intent)
        }
        for phrase in ["", "stop", "time", "the driver behind is approaching", "box box", "safety car", "the safety car is out", "he should push", "the battery is low", "should I order dinner", "he is catching us", "he is low on fuel", "it is raining", "look at that rain", "am I catching the bus"] {
            precondition(RadioIntent.parse(phrase,requireEngineer:false) == nil)
        }
        for invalid in [".22","-20","two cars","90.5 seconds","zero","twelve to twenty","21 or 22","4","91","a hundred","twenty more","sixty sixty"] {
            precondition(PitDuration.seconds(invalid) == nil,invalid)
        }
        precondition(RadioIntent.parse("stop listening",requireEngineer:true) == .micOff)
        precondition(RadioIntent.parse("engineer",requireEngineer:true) == .wake)
        print("Hands-free phrase checks passed.")
    }
}
