import Foundation

// What a driver can ask about. The question reader picks one of these, and the
// answer always comes from live data, never from the language model.
enum RaceTopic: String, CaseIterable {
    case gap, closing, tireWear, tiresToFinish, tireLife, rivalTires, rivalPace
    case pitStop, racePlan, safetyCar, undercut, overcut, pitExit, rivalStop
    case rain, fuel, battery, overtakeMode, attackOrDefend, wingDamage
    case penalties, position, lapsLeft, lapTime, findTime, unclear

    // Topics the strategy code answers. The rest are read straight from the data.
    var strategy: StrategyTopic? {
        switch self {
        case .tiresToFinish: return .finish
        case .tireLife: return .tires
        case .rivalTires: return .rivals
        case .pitStop: return .stop
        case .racePlan: return .racePlan
        case .safetyCar: return .safetyCar
        case .undercut: return .undercut
        case .overcut: return .overcut
        case .pitExit: return .traffic
        case .rivalStop: return .rivalStop
        case .rain: return .rain
        case .fuel: return .fuel
        case .attackOrDefend: return .battle
        default: return nil
        }
    }
}

struct RaceQuery: Equatable {
    enum Car: String, CaseIterable { case none, ahead, behind, leader }
    var topic: RaceTopic
    var car: Car
    var why: Bool // The driver wants the reason as well.
    init(_ topic: RaceTopic, _ car: Car = .none, why: Bool = false) {
        self.topic = topic
        self.car = car
        self.why = why
    }

    // These two are plain from the words, more surely than from a model.
    static func asksWhy(_ heard: String) -> Bool {
        let line = " "+heard.lowercased().split { !$0.isLetter }.joined(separator:" ")+" "
        return [" why "," how come "," the reason "," explain "].contains(where:line.contains)
    }
    private static func plain(_ heard: String) -> String {
        " "+heard.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator:" ")+" "
    }
    static func car(in heard: String, for topic: RaceTopic) -> Car {
        let line = plain(heard)
        func has(_ options: String...) -> Bool { options.contains { line.contains(" "+$0+" ") } }
        // Our lead over someone is a gap to the car behind, not to the leader.
        if has("my lead","our lead","lead do i have","lead do we have","lead have i got","lead have we got") { return .behind }
        if has("leader","lead","first","p1","p 1") { return .leader }
        // "How far back am I" is about the cars in front.
        if has("back am i","back are we","back i am","back we are") { return .ahead }
        if has("behind","back","chasing","following") { return .behind }
        if has("ahead","front") { return .ahead }
        if has("all over me","my tail","my gearbox","closing on me","gaining on me","my mirrors") { return .behind }
        guard topic == .closing else { return .none }
        // Someone closing on us comes from behind, unless we are the one doing it.
        return has("am i","are we","i m","we re","i am") ? .ahead : .behind
    }

    // Names that leave no doubt. They settle what a model got wrong.
    private static func named(_ line: String) -> RaceTopic? {
        let names: [(RaceTopic,[String])] = [
            (.safetyCar,["safety car","vsc"]),(.undercut,["undercut","under cut"]),(.overcut,["overcut","over cut"]),
            (.penalties,["penalty","penalties"]),(.rain,["inters","intermediates","rain","raining","full wets"]),
            (.fuel,["fuel","lifting","lift and coast"]),(.overtakeMode,["overtake mode"]),(.gap,["drs range"])
        ]
        return names.first { $0.1.contains { line.contains(" "+$0+" ") } }?.0
    }
    // Takes the topic a model chose, and reads the rest from the words. The model is right far more
    // often than not, so a rule here only changes the topics it is known to mix up.
    static func settle(_ found: RaceTopic, from heard: String) -> RaceQuery {
        let line = plain(heard)
        func has(_ options: String...) -> Bool { options.contains { line.contains(" "+$0+" ") } }
        func ends(_ options: String...) -> Bool { options.contains { line.hasSuffix(" "+$0+" ") } }
        // Being called in. The end of the line matters: "want me in the kitchen" is not for us.
        let calledIn = ["call me in","called me in","calling me in","want me in","bring me in","bringing me in"].contains { call in
            ["","now","yet","this lap","next lap","earlier","sooner"].contains { line.hasSuffix(" "+call+($0.isEmpty ? " " : " "+$0+" ")) }
        }
        guard found != .unclear || calledIn else { return RaceQuery(.unclear) }
        let other = has("he","they","him","them","car","guy","anyone","leader") && !has("my car","our car")
        let asksOther = ["has","have","did","is","are"].contains { opener in
            ["he","they","the car","the guy","that car","that guy","the leader","anyone"].contains { line.contains(" "+opener+" "+$0+" ") }
        }
        let name = named(line)
        var topic = found
        // What another car is running or doing stays about that car, whatever else is named.
        if let name, name == .gap || ![.rivalTires,.rivalStop,.rivalPace].contains(found) { topic = name }
        // A count gets a count. Lasting to the flag is another question.
        if topic == .tireLife, !has("how many","how long","how much","lap","laps","life","left") { topic = .tiresToFinish }
        if calledIn, name == nil, [.unclear,.position].contains(topic) { topic = .pitStop }
        if topic == .position, has("how far","distance to","gap to","lead over"), car(in:heard,for:.gap) != .none { topic = .gap }
        // Tires only change in a stop, whoever's they are.
        if [.tireWear,.rivalTires,.closing].contains(topic) {
            if asksOther, ends("stopped yet","pitted yet","changed tires","changed tyres","changed tires yet","changed tyres yet","been in yet"), !has("since","after","because") { topic = .rivalStop }
            else if !other, has("change tires","change tyres","change the tires","change the tyres") { topic = .pitStop }
        }
        if topic == .pitStop, asksOther, !has("i","we","me","us","my","our") { topic = .rivalStop }
        if topic == .position, has("would","will","if"), has("after a stop","after the stop","after i stop","if i stop","if i pit","if we pit","if we stop","come out") { topic = .pitExit }
        return RaceQuery(topic,car(in:heard,for:topic),why:asksWhy(heard))
    }

    // Reads a question by its words. Used when the iPhone has no language model, or it is too slow.
    static func rules(_ heard: String) -> RaceQuery? {
        let words = RadioIntent.withoutSpotter(heard).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty else { return nil }
        let said = Set(words), line = " "+words.joined(separator:" ")+" "
        func has(_ options: String...) -> Bool { options.contains(where:said.contains) }
        func phrase(_ options: String...) -> Bool { options.contains { line.contains(" "+$0+" ") } }
        let why = has("why") || phrase("how come","what s the reason","explain")
        let rear = has("behind","back"), front = has("ahead","front")
        let car: Car = has("leader","lead","first") || phrase("p 1","p1") ? .leader : rear ? .behind : front ? .ahead : .none
        // "He", "them" or a car's position mean someone else's car.
        let rival = has("he","him","his","they","them","their","rival","rivals","guy","anyone","anybody","car","cars") && !phrase("safety car","my car","our car")
        func query(_ topic: RaceTopic, _ car: Car? = nil) -> RaceQuery { RaceQuery(topic,car ?? .none,why:why) }

        if phrase("safety car","vsc","virtual safety") { return query(.safetyCar) }
        if has("penalty","penalties","warning","warnings") { return query(.penalties) }
        if has("undercut") || phrase("under cut") { return query(.undercut) }
        if has("overcut") || phrase("over cut") { return query(.overcut) }
        if has("rejoin","traffic") || phrase("come out","pit exit") { return query(.pitExit) }
        if has("rain","raining","rainy","weather","wet","wets","dry","drying","inters","intermediates","slicks","forecast") { return query(.rain) }
        if has("fuel","lifting","coasting") || phrase("lift and coast") { return query(.fuel) }
        let pit = has("pit","pits","pitted","pitting","box","boxed","boxing")
        if has("tires","tyres","tire","tyre","rubber","grip","softs","mediums","hards") && !pit {
            if rival && !has("my","our","these","we","i") { return query(.rivalTires,car) }
            if has("end","finish","make","flag","distance") || phrase("all the way","go long","to the line") { return query(.tiresToFinish) }
            if has("life","long","left","last","longer","many") { return query(.tireLife) }
            return query(.tireWear)
        }
        if phrase("make it to the end","go to the end","get to the end","go all the way","make it to the finish") { return query(.tiresToFinish) }
        if has("stops") || phrase("one stop","two stop","1 stop","2 stop","race plan","the plan") { return query(.racePlan) }
        if pit || phrase("come in","stopped yet","should i stop","should we stop","do we stop","do i stop") {
            return query(rival && !has("i","we","us","our","my") || phrase("did he","did they","has he","is he") ? .rivalStop : .pitStop,car)
        }
        if has("catching","catch","closing","gaining","losing","pulling","closer","faster","quicker","slower") {
            if phrase("losing time","gain time","lose time") && !rival { return query(.findTime) }
            if has("faster","quicker","slower") { return query(.rivalPace,car == .none ? .ahead : car) }
            return query(.closing,car != .none ? car : has("he","they","anyone") || phrase("catching me","catching us") ? .behind : .ahead)
        }
        if has("gap","gaps","interval","delta","close","far") { return query(.gap,car) }
        if phrase("find time","go faster","going wrong","doing wrong") { return query(.findTime) }
        if has("battery","energy","ers","charge","deploy") { return query(.battery) }
        if phrase("overtake mode","have overtake","use overtake") { return query(.overtakeMode) }
        if has("wing","damage","damaged") { return query(.wingDamage) }
        if phrase("laps left","laps to go","laps remaining","many laps","what lap","which lap") { return query(.lapsLeft) }
        if has("pace") || phrase("last lap","best lap","lap time","fastest lap") { return query(rival || car != .none ? .rivalPace : .lapTime,car) }
        if has("attack","push","defend","overtake","fight","strategy","conserve") || phrase("pass him","pass them","pass this","make the pass") { return query(.attackOrDefend) }
        if has("position","place","placed","p") || phrase("where am i","where are we") { return query(.position) }
        if rear || front { return query(.gap,car) }
        return nil
    }
}

// Picks a question out of everything the open microphone hears: the driver, the TV and the room.
enum Ear {
    private static let openers: Set<String> = ["what","whats","why","how","can","could","should","do","does","did","is","are","am","will","would",
                                               "where","when","who","which","has","have","tell","give","any"]
    private static let followers: Set<String> = ["i","we","you","he","she","they","it","there","the","my","our","their","his","these","this","that","anyone",
                                                 "me","us","about","s","is","are","do","does","should","can","will","far","many","much","long","old","bad","not","going"]
    private static let joins: Set<String> = ["engineer","hey","ok","okay","so","and","but","um","uh","right","now","mate","yeah"]
    static let longest = 20

    // The last stretch that sounds like a question, from its first word on.
    static func question(in heard: String, requireEngineer: Bool = false) -> (text: String, addressed: Bool)? {
        let input = RadioIntent.withoutSpotter(heard)
        var words = [(text:String,starts:Bool)]()
        var fresh = true
        for part in input.split(whereSeparator:\.isWhitespace) {
            words.append((String(part),fresh))
            fresh = part.last.map { ".?!".contains($0) } ?? false
        }
        func plain(_ i: Int) -> String {
            let word = words[i].text.lowercased().replacingOccurrences(of:"’",with:"'")
            return String(word.prefix { $0.isLetter })
        }
        // "What's" opens a question. "Can't" usually belongs to a statement.
        func contracted(_ i: Int) -> Bool {
            let word = words[i].text.lowercased().replacingOccurrences(of:"’",with:"'")
            return word.contains("'") && !word.contains("n't")
        }
        let called = words.indices.last { plain($0) == "engineer" }
        if requireEngineer && called == nil { return nil }
        // Anything said to the engineer by name counts, question or not.
        if let called, words.count-called-1 <= longest {
            let rest = words[(called+1)...].map(\.text).joined(separator:" ")
            if !rest.isEmpty { return (rest,true) }
            if requireEngineer { return nil }
        }
        let first = max(0,words.count-longest)
        for i in words.indices where i >= first && openers.contains(plain(i)) {
            let open = i == 0 || words[i].starts || joins.contains(plain(i-1))
            let next = i+1 < words.count ? plain(i+1) : ""
            // In mid-sentence, "is" and "are" are usually part of someone else's statement.
            let asks = followers.contains(next) && !["is","are","has","have","do","does","did"].contains(plain(i)) || contracted(i)
            if (open || asks) && words.count-i >= 2 { return (words[i...].map(\.text).joined(separator:" "),false) }
        }
        return nil
    }

    // A known phrase, on its own or at the end of other talk.
    static func instant(in heard: String, requireEngineer: Bool) -> RadioIntent? {
        if let whole = RadioIntent.exact(heard,requireEngineer:requireEngineer) { return whole }
        guard let question = question(in:heard,requireEngineer:requireEngineer) else { return nil }
        return RadioIntent.instant(question.text)
    }

    // Whether staying silent would leave a driver waiting. Chat about dinner needs no reply.
    static func aboutRacing(_ text: String) -> Bool {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with:["race","lap","laps","car","cars","pit","box","tire","tires","tyre","tyres","gap","battery","fuel","wing","position",
                                       "strategy","stop","ahead","behind","push","track","corner","sector","safety","rain","penalty","pace","engineer","finish","grip"])
    }
}
