import Foundation

@main struct ConversationTests {
    static func main() {
        var c = Conversation()
        var s = RaceSituation(session:51,driver:0,lap:5,position:6,total:15,goal:.automatic)
        s.charge = 60; s.frontCar = 3; s.ahead = 900
        func ask(_ query: FollowUp) -> Conversation.Reply { c.reply(query,current:s,at:50) }
        precondition(ask(.again) == .say("Which race question should I revisit?"))
        c.remember(.strategy(.battle),state:s,move:.attack,at:10)
        precondition(ask(.recap) == .say("On lap 5, we favored attacking."))
        s.ahead = 600
        precondition(ask(.changes) == .say("Front gap closed by 0.3 seconds."))
        s.frontCar = 4; s.charge = 40
        precondition(ask(.changes) == .say("Battery went from 60 to 40 percent."))
        c.remember(.strategy(.undercut),state:s,move:.plan,at:20)
        precondition(ask(.other) == .refresh(.strategy(.overcut)))
        precondition(ask(.earlier) == .refresh(.strategy(.battle)))
        c.remember(.reading(Int32(REQUEST_TYRES)),state:s,at:40)
        precondition(ask(.again) == .refresh(.reading(Int32(REQUEST_TYRES))))
        precondition(ask(.other) == .refresh(.strategy(.finish)))
        let next = RaceSituation(session:51,driver:0,lap:6,position:4,total:15,goal:.automatic)
        precondition(c.reply(.changes,current:next,at:55) == .say("We moved from P 6 to P 4."))
        for stale in [RaceSituation(session:52,driver:0,lap:5,position:6,total:15,goal:.automatic),
                      RaceSituation(session:51,driver:1,lap:5,position:6,total:15,goal:.automatic),
                      RaceSituation(session:51,driver:0,lap:7,position:6,total:15,goal:.automatic)] {
            precondition(c.reply(.again,current:stale,at:50) == .say("Which race question should I revisit?"))
        }
        precondition(c.reply(.again,current:s,at:220) == .say("Which race question should I revisit?"))
        let reply = PitReply(asked:50,topic:.undercut,situation:s)
        precondition(reply.accepts(s,at:55) && !reply.accepts(s,at:65) && !reply.accepts(next,at:55))
        s.frontCar = 6
        precondition(!reply.accepts(s,at:55))
        print("Conversation passed — context, alternatives, recall, changes, stale state and pit clarification.")
    }
}
