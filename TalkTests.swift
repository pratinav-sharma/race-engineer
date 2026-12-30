import Foundation

@main struct TalkTests {
    static func packet(_ held: UInt32, frame: UInt32, format: Int = 2025, code: String = "BUTN") -> [UInt8] {
        var p = [UInt8](repeating:0,count:45)
        p[0] = UInt8(format & 255); p[1] = UInt8(format >> 8); p[5] = 1; p[6] = 3; p[7] = 9
        for i in 0..<4 {
            p[23+i] = UInt8(truncatingIfNeeded:frame >> (8*i))
            p[33+i] = UInt8(truncatingIfNeeded:held >> (8*i))
        }
        for (i,c) in code.utf8.enumerated() { p[29+i] = c }
        return p
    }
    static func main() {
        // The decoder reads both seasons and leaves the race alone.
        var state = ButtonState()
        for format in [2025,2026] {
            let p = packet(0x8000_0001,frame:70000,format:format)
            precondition(buttonState(p,45,&state) == 1)
            precondition(state.held == 0x8000_0001 && state.frame == 70000 && state.uid == 9)
            var race = Race()
            precondition(feed(&race,p,45,10) == 0 && race.uid == 0)
        }
        precondition(buttonState(packet(1,frame:1),44,&state) == 0)
        precondition(buttonState(packet(1,frame:1,code:"SCAR"),45,&state) == 0)
        precondition(buttonState(packet(1,frame:1,format:2024),45,&state) == 0)

        let first = WheelButton(mask:0x10_0000)!
        precondition(first.name == "UDP Action 1" && first.free)
        precondition(WheelButton(mask:0x8000_0000)!.name == "UDP Action 12")
        precondition(WheelButton(mask:0x80)!.name == "D-pad down" && !WheelButton(mask:0x80)!.free)
        precondition(WheelButton(mask:0x8_0000)!.name == "Special button")
        for bad: UInt32 in [0,3,0x800,0x1000,0x100] { precondition(WheelButton(mask:bad) == nil) }
        precondition(WheelButton.pick(0x1000) == nil && WheelButton.pick(0) == nil)
        precondition(WheelButton.pick(0x1081)?.mask == 1 && WheelButton.pick(0x8000_0081)?.mask == 0x8000_0000)

        // Holding, letting go, other buttons, late packets and a new session.
        var wheel = WheelButtons()
        precondition(wheel.read(session:1,frame:5,held:4) == (4,0))
        precondition(wheel.read(session:1,frame:6,held:5) == (1,0))
        precondition(wheel.read(session:1,frame:5,held:0) == (0,0))
        precondition(wheel.read(session:1,frame:7,held:1) == (0,4))
        precondition(wheel.read(session:1,frame:7,held:1) == (0,0)) // Duplicated.
        precondition(wheel.read(session:1,frame:8,held:1) == (1,0)) // The release was lost.
        precondition(wheel.read(session:2,frame:1,held:0) == (0,1))
        precondition(wheel.read(session:2,frame:2,held:1) == (1,0))
        precondition(wheel.read(session:3,frame:1,held:1) == (1,0)) // The release was lost between sessions.

        let name = "talk-tests-\(ProcessInfo.processInfo.processIdentifier)"
        let shelf = TalkShelf(defaults:UserDefaults(suiteName:name)!)
        precondition(shelf.saved == nil)
        shelf.keep(WheelButton(mask:0x8000_0000)); precondition(shelf.saved?.name == "UDP Action 12")
        shelf.keep(nil); precondition(shelf.saved == nil)
        UserDefaults(suiteName:name)!.removePersistentDomain(forName:name)

        var turn = TalkTurn(pressed:10,held:true)
        precondition(turn.step(at:21,words:nil) == .wait && turn.step(at:22,words:nil) == .close)
        precondition(!turn.ends(releasedAt:10.2) && turn.ends(releasedAt:11))
        turn.opened = 10.5
        precondition(turn.step(at:16,words:nil) == .wait && turn.step(at:16.5,words:nil) == .close)
        precondition(turn.step(at:20,words:19) == .wait && turn.step(at:22.5,words:22) == .finish)
        precondition(turn.step(at:15,words:12.5) == .finish)
        turn.held = false
        precondition(turn.step(at:15,words:12.5) == .wait)
        let second = turn.again(at:12)!
        precondition(second.retried && !second.held && second.opened == nil && second.again(at:15) == nil)

        let examples: [(String,RadioIntent)] = [
            ("battery",.ask(.battery)),("Um, give me the gap",.ask(.gaps)),("Tell me about my tires",.ask(.tyres)),
            ("what about the gap to the car behind",.ask(.gaps)),("box box",.strategy(.stop,"box box")),
            ("He is catching us",.strategy(.trendBehind,"he is catching us")),
            ("are we catching",.strategy(.trendAhead,"we catching")),
            ("how long have my tires got left",.strategy(.tires,"how long have my tires got left")),
            ("the safety car is out",.strategy(.safetyCar,"safety car is out")),
            ("wing okay",.ask(.damage)),("my position",.ask(.status)),("20 seconds",.pitLoss(20,explicit:false)),
            ("is he pitting",.strategy(.rivalStop,"he pitting")),
            ("did the car behind pit",.strategy(.rivalStop,"did the car behind pit")),
            ("I think he's closing",.strategy(.trendBehind,"i think he s closing")),
            ("what lap are we on",.ask(.status)),("best lap so far",.ask(.pace)),
            ("Is anyone catching me",.strategy(.trendBehind,"anyone catching")),
            ("am I behind on fuel",.strategy(.fuel,"am i behind on fuel")),("stop talking",.quiet),
            ("are we doing one stop or two",.strategy(.racePlan,"are we doing one stop or two")),
            ("tell me when it gets wet",.strategy(.rain,"when it gets wet")),("car left battery",.ask(.battery)),
            ("um fuel okay",.strategy(.fuel,"fuel")),
            ("quiet",.quiet),("why",.strategy(.explain,"why")),("stop listening",.micOff)
        ]
        for (phrase,intent) in examples { precondition(RadioIntent.direct(phrase) == intent,phrase) }
        for phrase in ["","um","order me a pizza","do I have a time penalty","hello there"] { precondition(RadioIntent.direct(phrase) == nil,phrase) }
        print("Wheel button checks passed.")
    }
}
