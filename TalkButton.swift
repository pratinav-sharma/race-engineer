import Foundation

// The buttons the game reports. Names and bits follow EA's button flags.
struct WheelButton: Equatable {
    let mask: UInt32

    static let udpActions: UInt32 = 0xFFF0_0000
    // The throttle, the brake and the pause button can never open the radio.
    private static let reserved: UInt32 = 0x0000_1900
    private static let names = [
        "Cross or A","Triangle or Y","Circle or B","Square or X","D-pad left","D-pad right","D-pad up","D-pad down",
        "Options or Menu","L1 or LB","R1 or RB","L2 or LT","R2 or RT","Left stick click","Right stick click",
        "Right stick left","Right stick right","Right stick up","Right stick down","Special button"
    ]

    init?(mask: UInt32) {
        guard mask.nonzeroBitCount == 1, mask & Self.reserved == 0 else { return nil }
        self.mask = mask
    }

    // The button to use when several go down together. A UDP action does nothing else in the game.
    static func pick(_ down: UInt32) -> WheelButton? {
        let useful = down & udpActions != 0 ? down & udpActions : down & ~reserved
        return WheelButton(mask:useful & (~useful &+ 1))
    }

    var free: Bool { mask & Self.udpActions != 0 }
    var name: String {
        let bit = mask.trailingZeroBitCount
        return bit < Self.names.count ? Self.names[bit] : "UDP Action \(bit-Self.names.count+1)"
    }
}

struct TalkShelf {
    private static let key = "talk.button"
    var defaults = UserDefaults.standard
    var saved: WheelButton? { WheelButton(mask:UInt32(truncatingIfNeeded:defaults.integer(forKey:Self.key))) }
    func keep(_ button: WheelButton?) { defaults.set(Int(button?.mask ?? 0),forKey:Self.key) }
}

// Turns the game's list of held buttons into presses and releases.
struct WheelButtons {
    private var session: UInt64 = 0
    private var frame: UInt32 = 0
    private var held: UInt32 = 0

    mutating func read(session: UInt64, frame: UInt32, held now: UInt32) -> (down: UInt32, up: UInt32) {
        // UDP can deliver an old packet late or twice. It must not press the button again.
        guard session != self.session || frame > self.frame else { return (0,0) }
        let fresh = session != self.session
        let same = !fresh && now == held
        self.session = session
        self.frame = frame
        defer { held = now }
        // A new session starts with nothing pressed, even if the last release never arrived.
        if !same && fresh { return (now,held & ~now) }
        // The game reports changes only. The same buttons again mean the release was lost.
        return same ? (now,0) : (now & ~held,held & ~now)
    }
}

// One exchange with the engineer: a press, a question, and one more try if it was not understood.
struct TalkTurn: Equatable {
    static let silence = 6.0, longest = 12.0, hold = 0.5, waiting = 12.0, pause = 2.5
    var pressed: Double
    var held: Bool
    var opened: Double?
    var retried = false

    enum Step { case wait, finish, close }
    // Finish turns what was said into an answer. Close means nobody spoke.
    func step(at time: Double, words: Double?) -> Step {
        guard let opened else { return time-pressed >= Self.waiting ? .close : .wait }
        guard let words else { return time-opened >= Self.silence ? .close : .wait }
        // A long pause ends a held question too, in case the release never arrived.
        return time-opened >= Self.longest || held && time-words >= Self.pause ? .finish : .wait
    }
    // A quick tap keeps listening. Letting go after holding means the question is over.
    func ends(releasedAt time: Double) -> Bool { held && time-pressed >= Self.hold }

    func again(at time: Double) -> TalkTurn? {
        retried ? nil : TalkTurn(pressed:time,held:false,opened:nil,retried:true)
    }
}

extension RadioIntent {
    private static let fillers: Set<String> = ["um","uh","er","ok","okay","so","hey","engineer","mate","please","and","give","tell","me",
                                               "check","about","can","you","just","the","my","our","a","now","how","s","what","is","are","update","on"]
    private static func core(_ input: String) -> [String] {
        var words = input.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        while let first = words.first, fillers.contains(first) { words.removeFirst() }
        while let last = words.last, fillers.contains(last) { words.removeLast() }
        return words
    }
    // A known phrase, perhaps with a few extra words around it. Needs no interpreting.
    static func instant(_ heard: String) -> RadioIntent? {
        let input = withoutSpotter(heard)
        return exact(input) ?? exact(core(input).joined(separator:" "))
    }

    // The driver pressed a button to say this, so a looser reading is safe.
    static func direct(_ heard: String) -> RadioIntent? {
        let input = withoutSpotter(heard)
        // The general rules would hear only "stop" and give the pit call.
        let said = input.lowercased()
        if said.contains("one stop") || said.contains("two stop") { return .strategy(.racePlan,said) }
        if let exact = parse(input,requireEngineer:false) { return exact }
        let words = core(input)
        guard !words.isEmpty, words.count <= 12 else { return nil }
        let all = Set(input.lowercased().split { !$0.isLetter }.map(String.init))
        let core = words.joined(separator:" ")
        if let exact = parse(core,requireEngineer:false) { return exact }
        let spoken = Set(words)
        func has(_ options: String...) -> Bool { options.contains(where:spoken.contains) }
        if has("talking","quiet","silence") { return .quiet }
        if has("fuel") { return .strategy(.fuel,core) }
        if has("rain","raining","rainy","weather","wet","wets","dry","drying","inters","intermediates","slicks") { return .strategy(.rain,core) }
        if core.contains("safety car") { return .strategy(.safetyCar,core) }
        if has("rejoin","traffic") { return .strategy(.traffic,core) }
        if has("undercut") { return .strategy(.undercut,core) }
        if has("overcut") { return .strategy(.overcut,core) }
        let rival = has("he","his","him","they","their","rival","rivals","behind","ahead")
        if has("catching","closing","gaining") {
            return .strategy(all.isDisjoint(with:["he","they","behind","me","us"]) ? .trendAhead : .trendBehind,core)
        }
        if has("tires","tyres","tire","tyre","rubber","grip") {
            if rival { return .strategy(.rivals,core) }
            if has("end","finish") { return .strategy(.finish,core) }
            if has("life","last","long","left") { return .strategy(.tires,core) }
            return .ask(.tyres)
        }
        if !rival, has("stops") { return .strategy(.racePlan,core) }
        if has("pit","pits","pitted","pitting","box","boxed","boxing","stop","stopped","stopping") {
            return .strategy(rival ? .rivalStop : .stop,core)
        }
        if has("gap","gaps","interval","behind","ahead") { return .ask(.gaps) }
        if has("battery","energy","ers","charge") { return .ask(.battery) }
        if has("wing","damage","damaged") { return .ask(.damage) }
        if has("attack","push","defend","strategy","fight") { return .strategy(.battle,core) }
        if has("overtake") { return .ask(.overtake) }
        if has("pace") || ["last lap","best lap","lap time"].contains(where:core.contains) { return .ask(.pace) }
        if has("position","place","status","p","lap","laps") { return .ask(.status) }
        return nil
    }
}
