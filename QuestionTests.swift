import Foundation

// Questions in a driver's own words, the answers they get, and the lap calls.
@main struct QuestionTests {
    static func race(_ change: (inout Race) -> Void = { _ in }) -> Race {
        var r = Race()
        r.uid = 7; r.active = 1; r.race = 1; r.pos = 6; r.lap = 10; r.total = 29; r.format = 2025
        r.gap = 1240; r.behind = 870; r.toLeader = 15_300; r.lastMS = 90_400; r.bestMS = 90_100
        for i in [1,2,7,10,11] { withUnsafeMutableBytes(of:&r.seen) { $0.bindMemory(to:Double.self)[i] = 100 } }
        r.compound = 17; r.age = 9; r.wear = 20
        car(&r,0,1,0); car(&r,3,5,0,last:90_700); car(&r,1,6,1240); car(&r,2,7,870,last:90_100)
        r.player = 1
        change(&r)
        return r
    }
    static func car(_ r: inout Race, _ slot: Int, _ position: Int32, _ gap: Int32, last: Int32 = 90_000, pit: Int32 = 0) {
        withUnsafeMutableBytes(of:&r.field) {
            let cars = $0.bindMemory(to:Car.self)
            cars[slot].active = 1; cars[slot].position = position; cars[slot].gap = gap; cars[slot].lastMS = last; cars[slot].pit = pit
        }
    }
    static func answer(_ q: RaceQuery, _ r: Race, _ story: LapStory = LapStory()) -> String? {
        RaceAnswers.line(q,race:r,story:story,trends:(nil,nil),at:101)
    }

    static func main() throws {
        // The word rules are the fallback, so they must place nearly every question on their own.
        let rows = try String(contentsOfFile:"questions.tsv",encoding:.utf8).split(separator:"\n").map { $0.split(separator:"\t").map(String.init) }
        var wrong = [String]()
        for row in rows {
            let got = RaceQuery.rules(row[0]) ?? RaceQuery(.unclear)
            if got.topic.rawValue != row[1] || (row[2] != "any" && got.car.rawValue != row[2] && got.topic.strategy == nil) || got.why != (row[3] == "yes") {
                wrong.append("\(row[0]): \(got.topic) \(got.car) \(got.why)")
            }
        }
        setvbuf(stdout,nil,_IONBF,0)
        print("Word rules: \(rows.count-wrong.count) of \(rows.count).",wrong)
        precondition(wrong.count <= rows.count/10)
        // Top P's own questions from the first live race must never fail again.
        precondition(RaceQuery.rules("Can these tires go all the way?") == RaceQuery(.tiresToFinish))
        precondition(RaceQuery.rules("Why should we not pit under the safety car?") == RaceQuery(.safetyCar,why:true))
        precondition(RaceQuery.rules("What’s the gap between the car behind?") == RaceQuery(.gap,.behind))

        // The words repair what the model gets wrong, and leave a right answer alone.
        for (found,heard,want) in [(RaceTopic.position,"how far away is first place",RaceQuery(.gap,.leader)),
                                   (.position,"what's the distance to P1",RaceQuery(.gap,.leader)),
                                   (.gap,"what's my lead over second",RaceQuery(.gap,.behind)),
                                   (.gap,"what's my gap to the lead",RaceQuery(.gap,.leader)),
                                   (.unclear,"why did you not call me in",RaceQuery(.pitStop,why:true)),
                                   (.position,"do you want me in this lap",RaceQuery(.pitStop)),
                                   (.tireWear,"is now a good time to change tires",RaceQuery(.pitStop)),
                                   (.rivalTires,"has the car ahead of us changed tires yet",RaceQuery(.rivalStop,.ahead)),
                                   (.closing,"has the guy in front stopped yet",RaceQuery(.rivalStop,.ahead)),
                                   (.safetyCar,"do you want me in under the safety car",RaceQuery(.safetyCar)),
                                   (.pitExit,"if you bring me in now will I hit traffic",RaceQuery(.pitExit)),
                                   (.attackOrDefend,"do you want me in front of him or behind",RaceQuery(.attackOrDefend,.behind)),
                                   (.unclear,"do you want me in the kitchen",RaceQuery(.unclear)),
                                   (.gap,"what's the leader's lead over us",RaceQuery(.gap,.leader)),
                                   (.lapTime,"how far off my best was that lap",RaceQuery(.lapTime)),
                                   (.tireLife,"can these do one more lap",RaceQuery(.tireLife)),
                                   (.rivalTires,"is the car ahead on inters",RaceQuery(.rivalTires,.ahead)),
                                   (.rivalStop,"did he pit under the safety car",RaceQuery(.rivalStop)),
                                   (.pitStop,"box now to cover him",RaceQuery(.pitStop)),
                                   (.rivalPace,"is the dude behind in DRS range",RaceQuery(.gap,.behind)),
                                   (.pitStop,"did he pit",RaceQuery(.rivalStop)),
                                   (.closing,"is he catching me since he changed tires",RaceQuery(.closing,.behind)),
                                   (.position,"what position did I come out in",RaceQuery(.position)),
                                   (.position,"where would I come out",RaceQuery(.pitExit)),
                                   (.gap,"how many seconds has he got on me",RaceQuery(.gap)),
                                   (.position,"how far back am I",RaceQuery(.gap,.ahead)),
                                   (.unclear,"what a great race this is",RaceQuery(.unclear))] {
            let got = RaceQuery.settle(found,from:heard)
            precondition(got == want,"\(heard): \(got)")
        }
        for file in ["questions.tsv","questions-unseen.tsv","questions-final.tsv"] {
            for row in try String(contentsOfFile:file,encoding:.utf8).split(separator:"\n").map({ $0.split(separator:"\t").map(String.init) }) {
                let got = RaceQuery.settle(RaceTopic(rawValue:row[1])!,from:row[0])
                precondition(got.topic.rawValue == row[1] && (row[1] != "gap" || got.car.rawValue == row[2]),"\(row[0]): \(got)")
            }
        }

        // The open microphone: a question is found inside other talk, and statements are left alone.
        for (heard,question) in [("What’s the gap between the car behind?","What’s the gap between the car behind?"),
                                 ("and he brakes late into turn one what's the gap behind","what's the gap behind"),
                                 ("He is through. Can these tires go all the way","Can these tires go all the way"),
                                 ("right now why should we not pit under the safety car","why should we not pit under the safety car")] {
            precondition(Ear.question(in:heard)?.text == question,heard)
        }
        for heard in ["he can't get past the car ahead","he is low on fuel","the battery is low","look at that rain","the safety car is out","box box","","the driver behind is approaching"] {
            precondition(Ear.question(in:heard) == nil,heard)
        }
        precondition(Ear.instant(in:"and he brakes late what's the gap behind",requireEngineer:false) == .race(RaceQuery(.gap,.behind)))
        precondition(Ear.question(in:"what's the gap",requireEngineer:true) == nil)
        precondition(Ear.question(in:"lovely move engineer how are we doing",requireEngineer:true)?.addressed == true)
        precondition(Ear.instant(in:"Hey engineer, battery",requireEngineer:true) == .ask(.battery))
        precondition(Ear.instant(in:"Engineer",requireEngineer:true) == .wake)
        precondition(!Ear.aboutRacing("what do you want for dinner") && Ear.aboutRacing("is the track okay"))

        // Every reading gives a spoken line, with or without the data.
        let r = race()
        precondition(answer(RaceQuery(.gap,.behind),r) == "Car behind is 0.9 back.")
        precondition(answer(RaceQuery(.gap,.ahead),r) == "Car ahead is 1.2 up the road.")
        precondition(answer(RaceQuery(.gap,.leader),r) == "Leader is 15.3 ahead.")
        precondition(answer(RaceQuery(.gap),r) == "1.2 ahead. 0.9 behind.")
        precondition(answer(RaceQuery(.rivalPace,.ahead),r) == "Car ahead was 3 tenths slower than you last lap.")
        precondition(answer(RaceQuery(.rivalPace,.behind),r) == "Car behind was 3 tenths quicker than you last lap.")
        precondition(answer(RaceQuery(.lapsLeft),r) == "Lap 10 of 29. 19 to go after this one.")
        precondition(answer(RaceQuery(.penalties),r) == "No penalties." && answer(RaceQuery(.penalties),race { $0.penalty = 5 }) == "5 seconds of penalties.")
        precondition(answer(RaceQuery(.penalties),race { $0.penalty = 5; $0.warnings = 2; withUnsafeMutableBytes(of:&$0.field) { $0.bindMemory(to:Car.self)[1].penalties = 1 } })
                     == "You have a penalty to serve in the pits. 5 seconds of penalties. 2 warnings.")
        precondition(answer(RaceQuery(.closing,.leader),r) == "Leader is 15.3 ahead.")
        precondition(RadioIntent.instant("stop talking") == .quiet && RadioIntent.instant("be quiet please") == .quiet)
        precondition(answer(RaceQuery(.position),r) == "P 6. 1.2 to the car ahead.")
        precondition(answer(RaceQuery(.lapTime),r) == "Last lap 1 30.4. 3 tenths off your best.",answer(RaceQuery(.lapTime),r)!)
        precondition(answer(RaceQuery(.gap,.ahead),race { $0.pos = 1 }) == "You're leading. Nobody ahead.")
        for topic in RaceTopic.allCases where topic.strategy == nil && ![.battery,.tireWear,.wingDamage,.overtakeMode,.findTime,.unclear].contains(topic) {
            for car in RaceQuery.Car.allCases { precondition(answer(RaceQuery(topic,car),Race()) != nil && answer(RaceQuery(topic,car),r) != nil) }
        }
        precondition(RaceAnswers.spoken("P5. They were 2.5s back, 40% ERS.") == "P 5. They were 2.5 seconds back, 40 percent battery.")

        // Can they go the distance? A yes or a no, as soon as the set has done two laps.
        func finish(_ wear: Int32, _ age: Int32, lap: Int32 = 10) -> String {
            RaceSituation.read(race { $0.wear = wear; $0.age = age; $0.lap = lap },at:101,goal:.automatic)!.choices(for:.finish)[0].call
        }
        precondition(finish(18,9) == "Yes, they'll make it. About 58 percent worn at the flag.",finish(18,9))
        precondition(finish(22,9).hasPrefix("Just about.") && finish(36,9).hasPrefix("No.") && finish(60,9).contains("finished before"))
        var planned = RaceSituation.read(race { $0.wear = 40; $0.age = 10 },at:101,goal:.automatic)!
        planned.ownPlan = true; planned.noMoreStops = true; planned.staysOut = true
        precondition(!planned.choices(for:.finish)[0].call.hasPrefix("No.")) // Never against our own plan.
        // A safety car is when drivers ask this most.
        precondition(RaceSituation.read(race { $0.wear = 18; $0.age = 9; $0.caution = 1 },at:101,goal:.automatic)!.choices(for:.finish)[0].call.hasPrefix("Yes"))
        precondition(finish(3,1).contains("No reliable forecast"))

        // Lap calls: who is coming, by how much, and when.
        var story = LapStory()
        func lap(_ n: Int32, _ ahead: Int32, _ behind: Int32, caution: Int32 = 0) -> String? {
            let now = race { $0.lap = n; $0.gap = ahead; $0.behind = behind; $0.caution = caution; car(&$0,2,7,behind) }
            story.observe(now,packet:2,at:100)
            return story.call(now)
        }
        _ = lap(9,3000,4000)
        precondition(lap(10,3000,4000) == nil && lap(11,2950,3600) == "P 6. Car behind at 3.6, they took 4 tenths.",story.call(race { $0.lap = 11 }) ?? "nil")
        precondition(lap(12,2500,3200) == "P 6. 2.5 to the car ahead, you took 5 tenths. Car behind at 3.2, they took 4 tenths. They'll be with you in about 6 laps.",story.call(race { $0.lap = 12 }) ?? "nil")
        // A new car ahead must not inherit the last one's trend.
        let passed = race { $0.lap = 12; $0.pos = 5; $0.gap = 2000; car(&$0,1,5,2000); car(&$0,3,6,500); car(&$0,4,4,900) }
        precondition(answer(RaceQuery(.closing,.ahead),passed,story) == "Car ahead is 2.0 up the road.")
        precondition(lap(13,2500,3200,caution:1) == nil && lap(14,900,800) == nil)
        precondition(story.change(ahead:false) == nil)

        // The test log keeps what happened and a recording that replays.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("radio-log-\(ProcessInfo.processInfo.processIdentifier)")
        let log = RadioLog(folder:folder)
        for n in 1...6 { log.open(at:100,name:"race \(n)"); log.note("SAID  one",at:101); log.note("SAID  one",at:102) }
        var packet = [UInt8](repeating:0,count:1285); packet[6] = 2
        log.packet(Data(packet),at:101); log.packet(Data(packet),at:101.1); log.packet(Data(packet),at:101.3)
        log.close(); log.wait()
        let files = try FileManager.default.contentsOfDirectory(atPath:folder.path)
        precondition(files.count == 2*RadioLog.keep,"\(files)")
        let words = try String(contentsOf:folder.appendingPathComponent("race 6.txt"),encoding:.utf8)
        precondition(words == "    1.0  SAID  one\n")
        let replay = try Data(contentsOf:folder.appendingPathComponent("race 6.bin"))
        precondition(replay.count == 2*(6+1285))
        try FileManager.default.removeItem(at:folder)
        print("Question, lap call and test log checks passed.")
    }
}
