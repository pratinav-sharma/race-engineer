import Foundation
#if os(iOS)
import AVFoundation
import Speech
#endif

enum Question: Int32, CaseIterable {
    case gaps = 20, tyres, plan, battery, pace, damage, status, overtake
    var title: String {
        switch self {
        case .gaps: return "Gaps"
        case .tyres: return "Tires"
        case .plan: return "Pit plan"
        case .battery: return "ERS"
        case .pace: return "Lap time"
        case .damage: return "Wing"
        case .status: return "Status"
        case .overtake: return "Overtake"
        }
    }
}

enum CoachQuestion: String, CaseIterable {
    case focus = "Where to gain", lap = "Last lap", ideal = "Ideal lap", balance = "Balance"
}

enum RadioIntent: Equatable {
    case coach(CoachQuestion)
    case follow(FollowUp)
    case pitLoss(Int, explicit: Bool)
    case ask(Question), quiet, resume, micOff, wake
    case strategy(StrategyTopic, String), goal(RaceGoal)
    case race(RaceQuery)

    // The microphone also hears the spotter, perhaps in the middle of a question.
    static func withoutSpotter(_ heard: String) -> String {
        heard.replacingOccurrences(of:#"\b(car (left|right)|still (left|right)|both sides|clear)\b[.,]?"#,
                                   with:"",options:[.regularExpression,.caseInsensitive])
    }

    // Whole phrases keep engine commentary and unrelated conversation out.
    static func parse(_ heard: String, requireEngineer: Bool) -> RadioIntent? {
        read(heard,requireEngineer:requireEngineer,exactly:false)
    }
    // Only phrases with one meaning, so they can be answered at once.
    static func exact(_ heard: String, requireEngineer: Bool = false) -> RadioIntent? {
        read(heard,requireEngineer:requireEngineer,exactly:true)
    }

    private static func read(_ heard: String, requireEngineer: Bool, exactly: Bool) -> RadioIntent? {
        let input = withoutSpotter(heard)
        var words = input.lowercased().split { !$0.isLetter }.map(String.init)
        if words.first == "hey" { words.removeFirst() }
        let addressed = words.first == "engineer"
        if addressed { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        let phrase = words.joined(separator: " ")
        if phrase == "stop listening" || phrase == "microphone off" { return .micOff }
        guard addressed || !requireEngineer else { return nil }
        if let duration = PitDuration.seconds(input) {
            return .pitLoss(duration.value,explicit:duration.explicit)
        }
        switch phrase {
        case "": return addressed ? .wake : nil
        case "say again", "say that again", "repeat that", "and now", "what about now", "check again":
            return .follow(.again)
        case "what about before that", "previous question", "go back one", "previous topic":
            return .follow(.earlier)
        case "and the other one", "what about the other one", "what about the other option", "and the alternative":
            return .follow(.other)
        case "what changed", "what has changed", "what s changed", "what changed since then":
            return .follow(.changes)
        case "what did we decide", "what was our decision", "what was the last call":
            return .follow(.recap)
        case "and behind", "what about behind": return .strategy(.trendBehind,phrase)
        case "and ahead", "what about ahead": return .strategy(.trendAhead,phrase)
        case "why", "why is that", "explain that", "why that call": return .strategy(.explain,phrase)
        case "protect position", "let s settle", "protect the podium": return .goal(.protect)
        case "push for positions", "let s attack", "go for the win": return .goal(.attack)
        case "adaptive strategy", "reset strategy": return .goal(.automatic)
        case "strategy", "race strategy", "what s the strategy", "what should i do":
            return .strategy(.battle,phrase)
        case "quiet", "quiet radio", "important calls only", "less chatter", "shut up",
             "let me drive", "let me concentrate", "you re talking too much", "stop talking", "be quiet", "silence", "radio silence": return .quiet
        case "normal radio", "resume updates", "keep me updated", "keep me updated again": return .resume
        case "am i catching him", "are we catching him", "are we closing", "am i closing",
             "are we gaining", "am i gaining", "am i losing time", "are we losing time",
             "are we catching the car ahead", "am i catching the car ahead", "gap trend ahead":
            return .strategy(.trendAhead,phrase)
        case "is he catching me", "is he catching us", "is he gaining", "is he closing",
             "is the car behind catching me", "is the car behind closing", "is the car behind gaining",
             "are they catching me", "are they gaining on me", "am i pulling away", "gap trend behind":
            return .strategy(.trendBehind,phrase)
        case "gap", "gaps", "what s the gap", "what is the gap": return .ask(.gaps)
        case "gap behind", "what s the gap behind", "how far behind is he": return .race(RaceQuery(.gap,.behind))
        case "gap ahead", "what s the gap ahead", "how far ahead is he": return .race(RaceQuery(.gap,.ahead))
        case "tire life", "tyre life", "how long will these last", "how long will the tires last",
             "how many laps left on these tires", "how many laps left on these tyres":
            return .strategy(.tires,phrase)
        case "can we make it to the end", "can i make it to the end", "will these last to the finish",
             "will the tires last to the end", "will these tires last", "can we make it on these tires":
            return .strategy(.finish,phrase)
        case "tire", "tires", "tyre", "tyres", "tire wear", "tyre wear", "how are my tires",
             "how are the tires", "how are my tyres", "how are the tyres": return .ask(.tyres)
        case "battery", "battery level", "energy", "ers", "e r s", "how much battery do i have",
             "how s my battery", "what s my battery": return .ask(.battery)
        case "fuel", "fuel level", "fuel status", "how s my fuel", "how s our fuel", "how s the fuel",
             "how s fuel", "how much fuel is left", "am i good on fuel", "are we good on fuel",
             "am i short on fuel", "are we short on fuel": return .strategy(.fuel,phrase)
        case "overtake", "overtake mode", "can i use overtake", "can i use overtake mode",
             "do i have overtake", "do i have overtake mode", "is overtake available",
             "is overtake mode available": return .ask(.overtake)
        case "what tires is he on", "what tyres is he on", "what tires are they on", "what tyres are they on",
             "what tires is the car ahead on", "what tyres is the car ahead on",
             "what tires is the car behind on", "what tyres is the car behind on",
             "rival tires", "rival tyres", "how old are his tires", "how old are his tyres":
            return .strategy(.rivals,phrase)
        case "safety car plan", "what if there s a safety car", "what if there is a safety car",
             "what if we get a safety car": return .strategy(.safetyCar,phrase)
        case "where am i losing time", "where can i gain time", "where can i find time", "what should i work on",
             "coach me", "what am i doing wrong", "how do i go faster": return .coach(.focus)
        case "how was that lap", "how was my lap", "how did i do": return .coach(.lap)
        case "ideal lap", "what s my ideal lap", "how much time is left", "what s possible": return .coach(.ideal)
        case "balance", "how s the balance", "how s my balance", "do i have understeer", "do i have oversteer",
             "am i understeering", "am i oversteering": return .coach(.balance)
        case "rain", "weather", "forecast", "weather forecast", "any rain", "is it going to rain", "is rain coming",
             "when will it rain", "when does the rain start", "when will the rain stop", "when does it dry",
             "inters", "intermediates", "crossover", "are these the right tires", "are these the right tyres":
            return .strategy(.rain,phrase)
        case "race plan", "what s the race plan", "one stop or two", "one stop or two stop", "one stop or two stops", "how many stops are left",
             "how many stops do we have left", "how many stops left", "are we on a one stop",
             "are we on a two stop", "how many stops", "how many stops are we doing", "how many more stops", "what s the plan":
            return .strategy(.racePlan,phrase)
        case "undercut", "under cut", "can we undercut", "can we undercut him", "what about the undercut":
            return .strategy(.undercut,phrase)
        case "overcut", "over cut", "can we overcut", "can we overcut him", "what about the overcut":
            return .strategy(.overcut,phrase)
        case "pit exit", "traffic", "rejoin", "rejoin traffic", "where would we come out", "where do we come out",
             "where would i come out", "where do we rejoin", "where will i rejoin":
            return .strategy(.traffic,phrase)
        case "pit plan", "pit window", "planned stop", "when do we pit", "when are we boxing",
             "when are we pitting", "what s the pit plan": return .ask(.plan)
        case "last lap", "last lap time", "lap time", "best lap", "pace", "what was my last lap": return .ask(.pace)
        case "damage", "wing", "front wing", "wing damage", "how s my wing", "any damage": return .ask(.damage)
        case "race update", "position", "status", "race status", "what s my position": return .ask(.status)
        default: break
        }
        if exactly { return nil }
        // Require a question and a race subject. Ignore commentary and long conversations.
        guard words.count <= 22, let first = words.first,
              ["where","should","can","do","what","when","how","could","would","will","is","are"].contains(first),
              words.contains(where: { ["i","we","my","our","the"].contains($0) }) else { return nil }
        let tokens = Set(words)
        if phrase.hasPrefix("how many") && tokens.contains("stops") { return .strategy(.racePlan,phrase) }
        if phrase.contains("safety car") { return .strategy(.safetyCar,phrase) }
        if !tokens.isDisjoint(with:["rain","raining","weather","inters","intermediates","slicks","wets"]) { return .strategy(.rain,phrase) }
        if !tokens.isDisjoint(with:["tires","tyres","rubber","wear"]),
           !tokens.isDisjoint(with:["end","finish","make","last","distance"]) && !tokens.contains("long") {
            return .strategy(.finish,phrase)
        }
        if tokens.contains("fuel") { return .strategy(.fuel,phrase) }
        if tokens.contains("undercut") || phrase.contains("under cut") { return .strategy(.undercut,phrase) }
        if tokens.contains("overcut") || phrase.contains("over cut") { return .strategy(.overcut,phrase) }
        let topics: [(StrategyTopic,Set<String>)] = [
            (.traffic,["rejoin","traffic","exit"]), (.wing,["wing","damage","repair"]), (.stop,["pit","pitting","box","boxing","stop"]),
            (.tires,["tires","tyres","wear","rubber"]), (.energy,["battery","energy","ers","deploy","overtake"]),
            (.battle,["attack","push","defend","defense","defence","hold","pass","strategy","podium"])
        ]
        guard let topic = topics.first(where: { !$0.1.isDisjoint(with:tokens) })?.0 else { return nil }
        return .strategy(topic,phrase)
    }
}

#if os(iOS)
final class Commands {
    private var engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var generation = 0
    private var tapped = false
    private var revision = 0
    private(set) var lastPartial = 0.0 // When the newest words arrived.
    var isRunning: Bool { tapped && engine.isRunning }
    private var requireEngineer = false
    // A wheel button opened the mic. Holding it down waits for the release before answering.
    private var direct = false
    var holding = false
    private(set) var heard = false
    private var phrase = ""
    private var closing = false
    private var failures = 0
    private var started = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private(set) var retryAt = 0.0
    private var callback: ((String?,RadioIntent?,String) -> Void)?
    private var questionSince: Double? // When a question first appeared in what was heard.
    private(set) var struggling = false // Recognition keeps failing. It is still being retried.

    func cancel() {
        generation += 1
        callback = nil
        if tapped {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }
    // The driver let go. Answer with what was said instead of waiting for silence.
    func close() {
        guard tapped, !closing else { return }
        closing = true
        holding = false
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now()+0.8) { [weak self] in
            guard let self, self.generation == token else { return }
            self.finish(intent: self.understood)
        }
    }
    // Anything else that was said goes back as text, for the question reader to work out.
    private var understood: RadioIntent? {
        direct ? RadioIntent.instant(phrase) : Ear.instant(in: phrase, requireEngineer: requireEngineer)
    }
    private func finish(_ error: String? = nil, intent: RadioIntent? = nil) {
        let respond = callback, text = heard ? phrase : ""
        cancel()
        respond?(error,intent,text)
    }
    // Permission sheets can temporarily make the scene inactive. Resolve both
    // before starting audio, independently of packet arrival and radio playback.
    func authorize(_ done: @escaping (String?) -> Void) {
        guard recognizer?.supportsOnDeviceRecognition == true else {
            done("English on-device recognition unavailable. Use the topic buttons.")
            return
        }
        SFSpeechRecognizer.requestAuthorization { permission in
            DispatchQueue.main.async {
                guard permission == .authorized else { done("Allow Speech Recognition in Settings."); return }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    DispatchQueue.main.async { done(allowed ? nil : "Allow microphone access in Settings.") }
                }
            }
        }
    }

    var allowed: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVAudioSession.sharedInstance().recordPermission == .granted
    }

    func begin(requireEngineer: Bool, direct: Bool = false, _ done: @escaping (String?,RadioIntent?,String) -> Void) {
        cancel()
        callback = done
        questionSince = nil
        self.requireEngineer = requireEngineer
        self.direct = direct
        heard = false
        closing = false
        phrase = ""
        let token = generation
        guard let recognizer, recognizer.supportsOnDeviceRecognition, recognizer.isAvailable,
              SFSpeechRecognizer.authorizationStatus() == .authorized,
              AVAudioSession.sharedInstance().recordPermission == .granted else {
            finish("On-device speech unavailable. Check permissions or use the topic buttons.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers])
            try session.setActive(true)
            if let mic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
                try session.setPreferredInput(mic)
            }
            engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { finish("No microphone available."); return }
            let req = SFSpeechAudioBufferRecognitionRequest()
            request = req
            req.requiresOnDeviceRecognition = true
            req.shouldReportPartialResults = true
            req.contextualStrings = Question.allCases.map { $0.title } +
                ["Am I catching him", "Is the car behind closing", "Should I push", "What if there's a safety car", "Should we box", "One stop or two", "What tires is he on", "Protect position", "Is it going to rain", "Should we go to inters", "Where am I losing time", "How was that lap", "How's the balance"]
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
            tapped = true
            engine.prepare()
            try engine.start()
            started = now
            lastPartial = 0
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    if error != nil && result == nil {
                        if self.direct {
                            // 1110 means nobody spoke. Anything else this early means speech recognition is broken.
                            if !self.heard, !self.closing, self.now - self.started < 2, (error as NSError?)?.code != 1110 {
                                self.finish("Speech recognition isn’t working right now. Use the topic buttons on the Radio tab.")
                                return
                            }
                            self.finish(intent: self.heard ? self.understood : nil)
                            return
                        }
                        // 1110 means nobody spoke, which is normal. Keep trying after anything else, because
                        // the driver can't look at the phone to switch the microphone back on.
                        let broken = self.now - self.started < 2 && (error as NSError?)?.code != 1110
                        self.failures = broken ? self.failures + 1 : 0
                        self.struggling = self.failures >= 4
                        self.retryAt = self.now + Double(1 << min(self.failures, 5)) * 0.25
                        self.finish()
                        return
                    }
                    guard let result else { return }
                    // The spotter alone is not a question. The driver may not have started yet.
                    if self.direct, !result.isFinal, !RadioIntent.withoutSpotter(result.bestTranscription.formattedString)
                        .contains(where: { $0.isLetter || $0.isNumber }) { return }
                    self.failures = 0
                    self.struggling = false
                    self.lastPartial = self.now
                    self.revision += 1
                    let revision = self.revision
                    self.phrase = result.bestTranscription.formattedString
                    self.heard = true
                    let delay = result.isFinal || error != nil ? 0.0 : 0.6
                    DispatchQueue.main.asyncAfter(deadline: .now()+delay) { [weak self] in
                        guard let self, self.generation == token, self.revision == revision, !self.holding || delay == 0 else { return }
                        self.finish(intent: self.understood)
                    }
                    if !self.direct { self.listenThroughNoise(token) }
                }
            }
            // Allow the debounce timer to finish a phrase at the rotation boundary.
            DispatchQueue.main.asyncAfter(deadline: .now()+50) { [weak self] in
                guard let self, self.generation == token else { return }
                self.rotate(token)
            }
        } catch { finish(error.localizedDescription) }
    }
    // Commentary from the TV may never leave the pause that ends a question. Answer the
    // question inside it anyway, once there has been time to finish saying it.
    private func listenThroughNoise(_ token: Int) {
        let said = phrase
        guard Ear.question(in: said, requireEngineer: requireEngineer) != nil else { questionSince = nil; return }
        if questionSince == nil { questionSince = now }
        DispatchQueue.main.asyncAfter(deadline: .now()+1.5) { [weak self] in
            guard let self, self.generation == token, let since = self.questionSince else { return }
            // Read what is there now. The driver may have gone on since, and meant more than the first words.
            let latest = self.phrase
            if latest == said || self.now-since >= 4 {
                self.finish(intent: self.understood)
            } else if let intent = Ear.instant(in: said, requireEngineer: self.requireEngineer),
                      Ear.question(in: latest, requireEngineer: self.requireEngineer)?.text.split(separator: " ").count ?? 0 > Ear.longest-4 {
                self.finish(intent: intent) // The question was long ago, and only the TV has talked since.
            }
        }
    }
    private func rotate(_ token: Int) {
        guard generation == token else { return }
        if now - lastPartial < 0.8 && now - started < 55 {
            DispatchQueue.main.asyncAfter(deadline: .now()+0.8) { [weak self] in self?.rotate(token) }
        } else {
            finish()
        }
    }
}
#endif
