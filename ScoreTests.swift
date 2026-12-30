import Foundation

// Five cars, 5 km laps. We are slot 0. Order lists slots from first to last.
struct Track {
    var r = Race(), score = CallScore(), time = 100.0
    var order: [Int32] = [1,2,0,3,4], stops = [Int32](repeating:0,count:5)
    var lane = Set<Int32>(), gone = Set<Int32>(), gap: Int32 = 3000, penalties: Int32 = 0

    init() {
        r.uid = 9; r.race = 1; r.active = 1; r.player = 0; r.total = 20; r.lap = 5
        r.trackLength = 5000; r.resultStatus = 2; r.pitLossMS = 20_000
        send()
    }
    mutating func send() {
        time += 0.1
        r.seen.1 = time; r.seen.2 = time; r.seen.7 = time
        r.pos = Int32(order.firstIndex(of:0)!+1)
        r.pit = lane.contains(0) ? 1 : 0; r.stops = stops[0]
        r.aheadCar = r.pos > 1 ? order[Int(r.pos)-2]+1 : 0
        r.behindCar = r.pos < 5 ? order[Int(r.pos)]+1 : 0
        let state = self
        withUnsafeMutableBytes(of:&r.field) { raw in
            let cars = raw.bindMemory(to:Car.self)
            for (i,slot) in state.order.enumerated() {
                cars[Int(slot)] = Car(position:Int32(i+1),lap:state.r.lap,pit:state.lane.contains(slot) ? 1 : 0,stops:state.stops[Int(slot)],
                    active:state.gone.contains(slot) ? 0 : 1,gap:state.gap,lastMS:0,compound:17,age:3,penalties:state.penalties,distance:0)
            }
        }
        score.observe(r,packet:2,at:time)
    }
    mutating func say(_ move: Advice.Move, _ text: String = "Call.", _ topic: String = "stop") {
        score.called(Advice(move,text,""),about:topic,race:r,at:time)
    }
    mutating func go(_ lap: Int32, _ metres: Float = 100) { r.lap = lap; r.lapDistance = metres; send() }
    mutating func stop(_ slot: Int32, to next: [Int32]) {
        lane.insert(slot); send()
        order = next; stops[Int(slot)] += 1; send()
        lane.remove(slot); send()
    }
    mutating func flag(_ status: Int32 = 3) { r.resultStatus = status; r.active = 0; send() }
    var call: Debrief.Call { score.calls.last! }
}

@main struct ScoreTests {
    static func expect(_ c: Debrief.Call, _ followed: Bool?, _ won: [Int], _ lost: [Int], line: UInt = #line) {
        precondition(c.state == .scored && c.followed == followed && c.won == won && c.lost == lost,"line \(line): \(c)")
    }

    static func undercut() {
        var t = Track()
        t.say(.box); t.say(.box) // Saying it again is still one call.
        precondition(t.score.calls.count == 1 && t.call.state == .open)
        t.stop(0,to:[1,2,3,4,0])
        precondition(t.call.followed == true && t.call.state == .open) // Last, but nobody else has stopped.
        t.go(6); t.stop(2,to:[1,3,4,0,2]); t.stop(3,to:[1,4,0,2,3])
        t.go(7); t.stop(1,to:[4,1,0,2,3]); t.stop(4,to:[1,0,2,4,3])
        precondition(t.call.state == .open) // A lap on level terms first.
        t.go(8,50); precondition(t.call.state == .open)
        t.go(8,200)
        expect(t.call,true,[2],[])
        precondition(t.call.outcome(live:true) == "You boxed, gained 1 place.")
        // Later passes belong to the driver.
        t.order = [0,1,2,3,4]; t.go(9); t.flag()
        expect(t.call,true,[2],[])
    }

    static func ignored() {
        var t = Track()
        t.say(.box)
        t.go(6); t.stop(3,to:[1,2,0,4,3])
        precondition(t.call.followed == nil)
        t.go(7)
        precondition(t.call.followed == false && t.call.state == .open)
        t.go(12); t.stop(0,to:[1,2,4,3,0]); t.go(13,300)
        expect(t.call,false,[],[3]) // Only the car that did stop is compared.
        precondition(t.call.outcome(live:true) == "You stayed out, lost 1 place.")
        var d = Debrief(); d.calls = t.score.calls
        precondition(d.engineer == nil)
    }

    static func safetyCar() {
        // Staying out while the car behind takes a cheap stop.
        var t = Track()
        t.r.caution = 1; t.send()
        t.say(.stayOut,"Stay out.","safetyCar")
        t.stop(3,to:[1,2,0,4,3]); t.go(7)
        precondition(t.call.followed == nil) // Still under caution.
        t.r.caution = 0; t.send()
        precondition(t.call.followed == true && t.call.state == .open)
        t.go(10); t.stop(0,to:[1,2,4,3,0]); t.go(11,200)
        expect(t.call,true,[],[3])
        // Nobody stopped, so the call made no difference.
        t = Track(); t.r.caution = 1; t.send(); t.say(.stayOut); t.r.caution = 0; t.send()
        expect(t.call,true,[],[])
        // A changed mind replaces the first call. Boxing against advice is recorded as that.
        t = Track(); t.r.caution = 1; t.send(); t.say(.box); t.say(.stayOut)
        precondition(t.score.calls.count == 1 && t.call.move == "stayOut")
        t.stop(0,to:[1,2,3,4,0]); t.flag()
        expect(t.call,false,[],[3,4])
        precondition(t.call.outcome(live:true) == "You boxed, lost 2 places.")
    }

    // Rivals that stopped earlier are only on paper behind us.
    static func outOfStep() {
        var t = Track()
        t.stop(3,to:[1,2,0,3,4]); t.stop(4,to:[1,2,0,3,4])
        t.gap = 11_000; t.send() // Car 3 is 11 s back and effectively ahead. Car 4 is 22 s back and is not.
        t.say(.box)
        t.stop(0,to:[1,2,0,3,4]); t.go(6,200)
        t.flag()
        expect(t.call,true,[3],[])
        // The rival in the lane as we call has not paid for the stop yet.
        t = Track(); t.lane = [3]; t.send(); t.stops[3] = 1; t.send()
        t.say(.box,"Car behind has pitted. Box this lap.","rivalStop")
        t.lane = []; t.order = [1,2,0,4,3]; t.send()
        t.stop(0,to:[1,2,4,0,3]); t.go(6,200); t.stop(4,to:[1,2,0,3,4]); t.flag()
        expect(t.call,true,[],[])
        // A gap we can't read leaves that car out.
        t = Track(); t.stop(3,to:[1,2,0,3,4]); t.gap = 0; t.send(); t.say(.box); t.stop(0,to:[1,2,3,0,4]); t.flag()
        expect(t.call,true,[],[])
    }

    static func flagRules() {
        // Cars ahead have finished and gone inactive. A car behind that is inactive retired.
        var t = Track()
        t.say(.box); t.stop(0,to:[2,3,0,4,1])
        t.gone = [2,3,1]; t.flag()
        expect(t.call,true,[],[3])
        t.r.resultStatus = 2; t.r.active = 1; t.say(.attack)
        precondition(t.score.calls.count == 1)
        t = Track(); t.say(.box); t.flag(7)
        precondition(t.call.state == .void && t.call.outcome(live:true) == "Your race ended early, so no score.")
        t = Track(); t.say(.box); t.stop(0,to:[1,2,3,4,0]); t.r.red = 1; t.send()
        precondition(t.call.outcome(live:true) == "You boxed. A red flag reset the race, so no score.")
    }

    static func flashback() {
        var t = Track()
        t.go(5,1000); t.say(.box); t.go(5,2000)
        t.stop(0,to:[1,2,3,4,0])
        precondition(t.call.followed == true)
        t.stops[0] = 0; t.order = [1,2,0,3,4]; t.go(5,1500)
        precondition(t.call.followed == nil && t.call.state == .open)
        t.flag(); expect(t.call,false,[],[])
        t = Track(); t.go(5,1000); t.say(.box); t.go(5,500)
        precondition(t.score.calls.isEmpty)
        // Back past the point where the call had been scored.
        t = Track(); t.go(5,1000); t.say(.defend); t.order = [1,2,3,0,4]; t.go(6,1100)
        expect(t.call,nil,[],[3])
        t.order = [1,2,0,3,4]; t.go(6,500)
        precondition(t.call.state == .open && t.call.lost.isEmpty)
        t.go(6,1100); expect(t.call,nil,[],[])
    }

    static func battles() {
        var t = Track()
        t.say(.attack); t.r.mode = 3; t.send(); t.r.mode = 1
        t.order = [1,0,2,3,4]; t.go(5,4000); precondition(t.call.state == .open)
        t.go(6,200); expect(t.call,true,[2],[])
        t.say(.attack); t.go(7,300); expect(t.call,false,[],[])
        t.say(.defend); t.stop(2,to:[1,0,3,4,2])
        precondition(t.score.calls.count == 2) // The rival pitted, so there is nothing to judge.
        t.say(.hold); t.say(.attack,"Push now.","rivalStop"); t.say(.box,"Box if there's a safety car.")
        precondition(t.score.calls.count == 2)
        var d = Debrief(); d.calls = t.score.calls
        precondition(d.engineer! == (1,1))
        precondition(d.battleCalls[0].title == "Attack, called twice" && d.battleCalls[0].detail == "You used overtake once, and passed once.")
    }

    static func saving() throws {
        // One car won twice and lost once still counts once.
        func call(_ id: Int, _ won: [Int], _ lost: [Int]) -> Debrief.Call {
            Debrief.Call(id:id,lap:id,about:"stop",move:"box",text:"Box.",followed:true,won:won,lost:lost,state:.scored)
        }
        var d = Debrief(); d.calls = [call(1,[4,5],[]),call(2,[4],[]),call(3,[],[7])]
        precondition(d.engineer! == (1,3))
        let copy = try JSONDecoder().decode(Debrief.self,from:JSONEncoder().encode(d))
        precondition(copy == d)
        let old = try JSONDecoder().decode(Debrief.self,from:Data(#"{"session":9,"player":0,"laps":[]}"#.utf8))
        precondition(old.calls == nil && old.pitCalls.isEmpty)
        // After a restart mid-race the finished calls stay and an open one is closed off.
        var t = Track(); t.say(.box)
        let saved = [call(3,[4],[])] + [Debrief.Call(id:4,lap:5,about:"stop",move:"box",text:"Box.")]
        t.score = CallScore(); t.score.observe(t.r,packet:2,at:t.time,saved:saved)
        precondition(t.score.calls.count == 2 && t.score.calls[0] == saved[0] && t.score.calls[1].state == .void)
        t.say(.box); precondition(t.call.id == 5)
    }

    static func review() {
        // A renewed order moves the deadline to its own lap.
        var t = Track()
        t.say(.box,"Planned stop this lap."); t.go(6,4900); t.say(.box,"Car behind has pitted. Box next lap.")
        t.go(7); precondition(t.score.calls.count == 1 && t.call.followed == nil)
        t.stop(0,to:[1,2,3,4,0]); precondition(t.call.followed == true)
        // Stay out, repeated under a safety car, lasts until green.
        t = Track(); t.say(.stayOut); t.r.caution = 1; t.go(6); t.say(.stayOut)
        t.go(8); precondition(t.call.followed == nil)
        t.r.caution = 0; t.send(); precondition(t.call.followed == true)
        // An ignored box call keeps its cost when the safety car comes in.
        t = Track(); t.r.caution = 1; t.send(); t.say(.box)
        t.stop(3,to:[1,2,0,4,3]); t.go(6); t.say(.stayOut); t.r.caution = 0; t.send()
        precondition(t.score.calls.count == 2 && t.score.calls[0].followed == false)
        t.go(10); t.stop(0,to:[1,2,4,3,0]); t.go(11,200)
        expect(t.score.calls[0],false,[],[3])
        // Taken back on the same lap, the stops made meanwhile belong to the new call.
        t = Track(); t.r.caution = 1; t.send(); t.say(.box); t.stop(3,to:[1,2,0,4,3]); t.say(.stayOut)
        t.r.caution = 0; t.send(); t.go(10); t.stop(0,to:[1,2,4,3,0]); t.go(11,200)
        precondition(t.score.calls.count == 1)
        expect(t.call,true,[],[3])
        // A drive-through is not a stop.
        t = Track(); t.say(.stayOut)
        t.penalties = 1; t.lane = [2]; t.send(); t.penalties = 0; t.send()
        t.lane = []; t.order = [1,0,3,4,2]; t.go(7); t.go(8)
        expect(t.call,true,[],[])
        // A flashback after a restart still takes calls back.
        let made = Debrief.Call(id:0,lap:8,about:"stop",move:"box",text:"Box.",followed:true,won:[3],state:.scored,at:7.5,done:9.5)
        t = Track(); t.go(9,2000); t.score = CallScore(); t.score.observe(t.r,packet:2,at:t.time,saved:[made])
        precondition(t.score.calls[0].state == .void && t.score.calls[0].won.isEmpty)
        t.go(7); precondition(t.score.calls.isEmpty)
        precondition(Debrief.Call(id:0,lap:8,about:"stop",move:"box",text:"Box.").outcome(live:false) == "No result, because the race data stopped.")
    }

    static func secondReview() {
        // We pass the car ahead as it slows for the lane, then rejoin behind it.
        var t = Track()
        t.lane = [2]; t.order = [1,0,2,3,4]; t.send(); t.say(.box)
        t.stops[2] = 1; t.lane = []; t.order = [1,0,3,4,2]; t.send()
        t.stop(0,to:[1,3,4,2,0]); t.go(6); t.go(7,200); t.stop(3,to:[1,4,2,0,3]); t.stop(4,to:[1,2,0,3,4]); t.flag()
        expect(t.call,true,[],[])
        // A new attack on the next car is its own call.
        t = Track(); t.say(.attack); t.order = [1,0,2,3,4]; t.send(); t.say(.attack); t.say(.attack)
        precondition(t.score.calls.count == 2)
        // First seen in the lane, a rival can't be compared.
        t = Track(); t.score = CallScore(); t.lane = [3]; t.stops = [1,1,1,1,1]; t.send(); t.say(.stayOut)
        t.lane = []; t.stops[3] = 2; t.order = [1,2,0,4,3]; t.send(); t.go(7); t.order = [1,2,3,0,4]; t.flag()
        expect(t.call,true,[],[])
        // Past the pit entry on the same lap, the box call was ignored.
        t = Track(); t.r.caution = 1; t.send(); t.say(.box); t.go(5,4950); t.say(.stayOut)
        precondition(t.score.calls.count == 2 && t.score.calls[0].followed == false)
        // A flashback to between the two brings the first one back.
        t = Track(); t.go(5,1000); t.say(.box); t.go(5,3000); t.say(.stayOut)
        precondition(t.score.calls.count == 1 && t.call.move == "stayOut")
        t.go(5,2000); precondition(t.score.calls.count == 1 && t.call.move == "box")
        t.stop(0,to:[1,2,3,4,0]); precondition(t.call.followed == true)
    }

    static func main() throws {
        secondReview()
        review()
        undercut(); ignored(); safetyCar(); outOfStep(); flagRules(); flashback(); battles()
        try saving()
        print("Call score tests passed: followed, ignored, out of step, flashbacks, flag and saved races.")
    }
}
