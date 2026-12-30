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
        // UDP can deliver an old packet late. It must not press the button again.
        guard session != self.session || frame >= self.frame else { return (0,0) }
        self.session = session
        self.frame = frame
        defer { held = now }
        return (now & ~held,held & ~now)
    }
}

// One exchange with the engineer: a press, a question, and one more try if it was not understood.
struct TalkTurn: Equatable {
    static let silence = 6.0, longest = 12.0, hold = 0.5, waiting = 12.0
    let pressed: Double
    var held: Bool
    var opened: Double?
    var retried = false

    enum Step { case wait, finish, close }
    // Finish turns what was said into an answer. Close means nobody spoke.
    func step(at time: Double, heard: Bool) -> Step {
        guard let opened else { return time-pressed >= Self.waiting ? .close : .wait }
        if !heard { return time-opened >= Self.silence ? .close : .wait }
        return time-opened >= Self.longest ? .finish : .wait
    }
    // A quick tap keeps listening. Letting go after holding means the question is over.
    func ends(releasedAt time: Double) -> Bool { held && time-pressed >= Self.hold }

    func again(at time: Double) -> TalkTurn? {
        retried ? nil : TalkTurn(pressed:time,held:false,opened:nil,retried:true)
    }
}

extension RadioIntent {
    // The driver pressed a button to say this, so a looser reading is safe.
    static func direct(_ input: String) -> RadioIntent? {
        if let exact = parse(input,requireEngineer:false) { return exact }
        var words = input.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let fillers: Set<String> = ["um","uh","er","ok","okay","so","hey","engineer","mate","please","and","give","tell","me",
                                    "check","about","can","you","just","the","my","our","a","now","how","s","what","is","are","update","on"]
        while let first = words.first, fillers.contains(first) { words.removeFirst() }
        while let last = words.last, fillers.contains(last) { words.removeLast() }
        guard !words.isEmpty, words.count <= 12 else { return nil }
        let core = words.joined(separator:" ")
        if let exact = parse(core,requireEngineer:false) { return exact }
        let said = Set(words)
        func has(_ options: String...) -> Bool { options.contains(where:said.contains) }
        if core.contains("safety car") { return .strategy(.safetyCar,core) }
        if has("rejoin","traffic") { return .strategy(.traffic,core) }
        if has("undercut") { return .strategy(.undercut,core) }
        if has("overcut") { return .strategy(.overcut,core) }
        if has("catching","closing","gaining") { return .strategy(has("i","we","ahead","front") ? .trendAhead : .trendBehind,core) }
        if has("tires","tyres","tire","tyre","rubber","grip") {
            if has("he","his","rival","rivals","they","their") { return .strategy(.rivals,core) }
            if has("end","finish") { return .strategy(.finish,core) }
            if has("life","last","long","left") { return .strategy(.tires,core) }
            return .ask(.tyres)
        }
        if has("pit","pitting","box","boxing","stop") { return .strategy(.stop,core) }
        if has("gap","gaps","interval","behind","ahead") { return .ask(.gaps) }
        if has("battery","energy","ers","charge") { return .ask(.battery) }
        if has("wing","damage","damaged") { return .ask(.damage) }
        if has("attack","push","defend","strategy","fight") { return .strategy(.battle,core) }
        if has("overtake") { return .ask(.overtake) }
        if has("position","place","status","p") { return .ask(.status) }
        if has("pace","lap","time") { return .ask(.pace) }
        return nil
    }
}
