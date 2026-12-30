import SwiftUI
import Network
import AVFoundation
import Darwin
import UIKit

func address() -> String {
    var head: UnsafeMutablePointer<ifaddrs>? = nil
    guard getifaddrs(&head) == 0, let first = head else { return "Check Wi-Fi" }
    defer { freeifaddrs(first) }
    var node = head
    while let item = node?.pointee {
        node = item.ifa_next
        if String(cString: item.ifa_name) == "en0", let a = item.ifa_addr,
           a.pointee.sa_family == UInt8(AF_INET) {
            var buf = [CChar](repeating: 0, count: 64)
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &buf, 64, nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: buf)
            }
        }
    }
    return "Check Wi-Fi"
}

final class Radio: ObservableObject {
    @Published var status = "Starting"
    @Published var ip = ""
    @Published var board = Board()
    @Published private(set) var call = RaceCall.waiting
    private var callTracker = CallTracker()
    // Packets are arriving, but none of them can be decoded.
    var wrongFormat: Bool { unread > 0 && last == 0 }
    @Published var muted = false { didSet { if muted { silence(); voice.disarm(); armedUntil = 0; armAfter = 0 } } }
    @Published var recording = false
    @Published var note = ""
    let voice = EngineerVoice(renderer: naturalRenderer(), quickLines: Spotter.Call.allCases.map(\.rawValue))
    var listener: NWListener?
    var peers = [ObjectIdentifier:NWConnection]()
    var race = Race()
    var timer: Timer?
    var last = 0.0
    var state = "Listening"
    var now: Double { ProcessInfo.processInfo.systemUptime }
    var capture = Data()
    var began = 0.0
    private var writer: FileHandle?
    private var captureName = ""
    private var savedBytes = 0
    @Published var demo = false
    @Published private(set) var strategyDemo = false
    // Time trial coaching. The log is the latest session, on screen or from the last drive.
    @Published private(set) var trial: TrialBoard?
    @Published private(set) var trialLog: TrialLog?
    @Published private(set) var trialTrack = TrialLog() // The track being driven, for the live map.
    @Published private(set) var trialIsLatest = UserDefaults.standard.bool(forKey:"debrief.trial")
    private var coach = LapCoach()
    private var trialDemo: TrialDemo?
    private let trialShelf = DispatchQueue(label:"trial.shelf",qos:.utility)
    private var rainDemo = false
    @Published private(set) var listening = false
    @Published private(set) var authorizing = false
    private var permissionGeneration = 0
    @Published var handsFree = false {
        didSet {
            pauseMic()
            prompt = ""
            resumeMic = false
            permissionGeneration += 1
            let token = permissionGeneration
            authorizing = handsFree
            if handsFree {
                commands.authorize { [weak self] error in
                    guard let self, token == self.permissionGeneration else { return }
                    self.authorizing = false
                    if let error {
                        self.handsFree = false
                        self.prompt = error
                    }
                }
            } else { restorePlayback() }
        }
    }
    @Published var noisyRoom = false { didSet { pauseMic() } }
    @Published var quiet = false
    @Published var raceGoal = RaceGoal.automatic {
        didSet { conversation = Conversation(); resetStrategy() }
    }
    @Published var tacticalCalls = true
    @Published var spotterCalls = true { didSet { if !spotterCalls { restSpotter() } } }
    // Which side has a car right now.
    @Published private(set) var alongside = Spotter.Side.none
    private var spotter = Spotter()
    private var armedUntil = 0.0
    private var armAfter = 0.0
    @Published var useAI = true {
        didSet { cancelRequest() }
    }
    var settings: PlayerSettings {
        get { PlayerSettings(goal:raceGoal,quiet:quiet,noisyRoom:noisyRoom,tactics:tacticalCalls,useAI:useAI,spotter:spotterCalls) }
        set {
            // Setting the same value again would interrupt the radio.
            if raceGoal != newValue.goal { raceGoal = newValue.goal }
            if quiet != newValue.quiet { quiet = newValue.quiet }
            if noisyRoom != newValue.noisyRoom { noisyRoom = newValue.noisyRoom }
            if tacticalCalls != newValue.tactics { tacticalCalls = newValue.tactics }
            if useAI != newValue.useAI { useAI = newValue.useAI }
            if spotterCalls != newValue.spotter { spotterCalls = newValue.spotter }
        }
    }
    @Published private(set) var advice: Advice?
    @Published private(set) var adviceSource = ""
    @Published private(set) var strategyStatus = "" { didSet { statusSince = now } }
    private var statusSince = 0.0
    // Free races and the season pass. The demo never needs either.
    @Published private(set) var races = FreeRaceShelf().saved
    @Published private(set) var locked = false
    var pass = PassState.unknown { didSet { updateLock() } }
    private var resumeMic = false
    private var session: UInt64 = 0
    private var liveReport = Debrief()
    private var demoReport = Debrief()
    private var liveScore = CallScore()
    private var demoScore = CallScore()
    @Published private(set) var report = Debrief.loadLatest()
    private var pitStrategy = PitStrategy()
    private var safety = SafetyCarPlan()
    private var cautionRadio = CautionRadio()
    private var rivals = RivalWatch()
    private var rain = RainPlan()
    private var rainRadio = RainRadio()
    @Published private(set) var rainCall: RainCall?
    private var meter = PitLossMeter()
    private var racePlanner = RacePlan()
    private var planRadio = PlanRadio()
    @Published private(set) var racePlan: RacePlan.Choice?
    private var manualLoss = false
    // The answer prepared for a safety car while the race is still green.
    @Published private(set) var safetyCarPlan: Advice?
    private var conversation = Conversation()
    private var awaitingLoss: PitReply?
    @Published private(set) var pitAssessment: PitAssessment?
    @Published private(set) var pitLoss = 0
    private var stint = Stint()
    private var fuel = FuelWatch() // Follows the session itself, so a pause keeps its laps.
    @Published private(set) var tireForecast: TireForecast?
    private var gapHistory = GapHistory()
    private var watch = TacticalWatch()
    private var request: StrategyRequest?
    private var reasoning: Task<Void,Never>?
    private var lastAdvice: (RaceSituation,Double,StrategyTopic)?
    private var strategyAfter = 0.0
    private var addressUntil = 0.0
    private var micAfter = 0.0
    private var routine = false // A lap call is the latest line, so a box order may cut it off.
    private var pendingLap: (lap: Int32, expires: Double)?
    @Published var transcript = [String]()
    @Published var diagnostics = ""
    @Published var prompt = ""
    private let commands = Commands()
    private var tick = 0
    private var count = 0
    private var invalid = 0
    private var unread = 0 // Since the last packet that decoded.
    private var source: ObjectIdentifier?
    private var alerts = AlertQueue()
    private var peerSeen = [ObjectIdentifier:Double]()
    private var lastIPCheck = 0.0

    private func pauseMic() {
        addressUntil = 0
        if listening {
            commands.cancel()
            listening = false
        }
    }
    private func restorePlayback() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
    }
    private func cancelRequest() {
        reasoning?.cancel()
        reasoning = nil
        request = nil
        if !strategyStatus.isEmpty { strategyStatus = "" }
    }

    private func resetStrategy() {
        awaitingLoss = nil
        cancelRequest()
        watch = TacticalWatch()
        lastAdvice = nil
        if advice != nil { advice = nil; adviceSource = "" }
    }

    func silence() {
        cancelRequest()
        pendingLap = nil
        voice.stop()
        pauseMic()
        micAfter = now + 0.4
    }
    func say(_ message: String, urgent: Bool = false) {
        guard !message.isEmpty else { return }
        if urgent { silence() }
        if !urgent && voice.inCall { return }
        voice.stop()
        routine = false
        strategyAfter = now + 6
        transcript.insert(message, at: 0)
        if transcript.count > 5 { transcript.removeLast() }
        guard !muted else { return }
        do {
            pauseMic()
            micAfter = now + 0.6
            let audio = AVAudioSession.sharedInstance()
            if !handsFree { try audio.setCategory(.playback, options: [.mixWithOthers]) }
            try audio.setActive(true)
            try voice.speak(message)
        } catch { note = error.localizedDescription }
    }
    private func restSpotter() {
        spotter = Spotter()
        armedUntil = 0
        armAfter = 0
        if alongside != .none { alongside = .none }
        voice.disarm()
    }

    // Runs on every motion packet, so a call never waits for the screen's own clock.
    private func watchSides(_ time: Double) {
        guard spotterCalls else { return }
        let call = spotter.observe(race,busy:voice.inCall,at:time)
        if alongside != spotter.side { alongside = spotter.side }
        guard !muted else { return }
        if spotter.near {
            // A phone call or new headphones can stop the sound output, so check again.
            if time >= armAfter, armedUntil == 0 || !voice.isArmed {
                armAfter = time + 1
                do {
                    let audio = AVAudioSession.sharedInstance()
                    if !handsFree { try audio.setCategory(.playback, options: [.mixWithOthers]) }
                    try audio.setActive(true)
                    voice.arm()
                } catch { note = error.localizedDescription }
            }
            armedUntil = time + 15
        }
        // The microphone stays on, and these words are taken out of what it hears.
        if let call { voice.cutIn(call.rawValue) }
    }

    // A sample gives way to a call that is being spoken, and any later call cuts it off.
    func playSample(_ id: String) {
        guard !voice.inCall else { return }
        // Pause only the microphone. Calls waiting for their turn must survive.
        pauseMic()
        micAfter = now + 0.6
        do {
            let audio = AVAudioSession.sharedInstance()
            if !handsFree { try audio.setCategory(.playback, options: [.mixWithOthers]) }
            try audio.setActive(true)
            voice.playSample(id)
        } catch { note = error.localizedDescription }
    }
    func answer(_ kind: Int32, urgent: Bool) {
        guard !locked else { return }
        var buf = [CChar](repeating: 0, count: 256)
        let time = now
        // The game's planned stop must not contradict the rain call.
        if kind == REQUEST_PLAN || (kind == REQUEST_STATUS && windowOK(&race,time) != 0 && race.ideal <= race.lap+1),
           let snapshot = situation(at:time), let weather = snapshot.weather, weather.overridesStop {
            conversation.remember(.strategy(.rain),state:snapshot,move:weather.advice.move,at:time)
            show(weather.advice,for:snapshot,topic:.rain,at:time)
            say((kind == REQUEST_STATUS ? "Lap \(race.lap), P \(race.pos). " : "") + weather.advice.call,urgent:urgent)
            return
        }
        if radioLine(&race,kind,time,&buf,256) > 0 {
            if urgent, Question(rawValue:kind) != nil, let snapshot = situation(at:time) {
                awaitingLoss = nil
                conversation.remember(.reading(kind),state:snapshot,at:time)
                lastAdvice = nil
                advice = nil
                adviceSource = ""
            }
            say(String(cString: buf),urgent: urgent)
        }
    }
    private func canListen(_ time: Double) -> Bool {
        handsFree && !locked && !authorizing && timer != nil && UIApplication.shared.applicationState == .active &&
        (race.race != 0 || race.timeTrial != 0) && race.paused == 0 && fresh(&race,1,time) != 0 && fresh(&race,2,time) != 0
    }

    private func updateMic(_ time: Double) {
        guard canListen(time) else {
            if listening { pauseMic(); restorePlayback() }
            return
        }
        if listening && !commands.isRunning {
            pauseMic()
            micAfter = time + 1
        }
        if voice.isSpeaking { micAfter = time + 0.4; return }
        if noisyRoom && addressUntil > 0 && time >= addressUntil {
            pauseMic()
            prompt = ""
        }
        guard !listening, !voice.spotting, time >= max(micAfter,commands.retryAt), time >= alerts.holdUntil else { return }
        commands.begin(requireEngineer: noisyRoom && time >= addressUntil) { [weak self] error, intent in
            guard let self else { return }
            self.listening = false
            if let error {
                self.handsFree = false
                self.prompt = error
                return
            }
            guard let intent, self.canListen(self.now) else { return }
            switch intent {
            case .follow(let follow):
                guard let current = self.situation(at:self.now), self.now >= self.alerts.holdUntil else { return }
                switch self.conversation.reply(follow,current:current,at:self.now) {
                case .refresh(.strategy(let topic)): self.askStrategy(topic)
                case .refresh(.reading(let kind)): self.answer(kind,urgent:true)
                case .say(let line): self.say(line,urgent:true)
                }
            case .pitLoss(let seconds, let explicit):
                guard let state = self.situation(at:self.now) else { return }
                let reply = self.awaitingLoss.flatMap { $0.accepts(state,at:self.now) ? $0.topic : nil }
                guard explicit || reply != nil else { return }
                self.configureLoss(seconds)
                self.askStrategy(reply ?? .traffic)
            case .micOff:
                self.cancelRequest()
                self.handsFree = false
            case .goal(let goal):
                self.raceGoal = goal
                self.say("Race goal. " + goal.rawValue + ".",urgent:true)
            case .strategy(let topic,let question):
                self.askStrategy(topic,question:question)
            case .wake:
                self.addressUntil = self.now + 5
                self.prompt = "Ready"
            case .quiet:
                self.cancelRequest()
                self.quiet = true
                self.prompt = "Important calls only"
            case .resume:
                self.quiet = false
                self.prompt = "Normal radio"
            case .coach(let question): self.askCoach(question)
            case .ask(let topic):
                self.prompt = topic.title
                self.answer(topic.rawValue,urgent:true)
            }
        }
        listening = commands.isRunning
    }

    func configureLoss(_ seconds: Int) {
        guard (5...90).contains(seconds) || seconds == 0 else { return }
        resetStrategy()
        manualLoss = seconds > 0
        setPitLoss(&race,Int32(seconds*1000))
        pitLoss = seconds
    }

    private func situation(at time: Double) -> RaceSituation? {
        guard !locked, var snapshot = RaceSituation.read(race,at:time,goal:raceGoal) else { return nil }
        let trends = gapHistory.changes(at:time)
        snapshot.forecast = stint.forecast(race,at:time)
        snapshot.pitAdvice = pitStrategy.assess(race,at:time,lapsLeft:snapshot.forecast?.lapsLeft)
        snapshot.fuel = fuel.advice(race,at:time)
        snapshot.rivals = RivalWatch.tires(race,at:time)
        snapshot.rivalStop = rivals.standing(race) ?? rivals.recent(at:time)
        snapshot.weather = rain.call(race,plan:safety,lapsLeft:snapshot.forecast?.lapsLeft,at:time)
        snapshot.rainAnswer = rain.answer(race,current:snapshot.weather)
        snapshot.safetyCar = rain.underCaution(race,plan:safety,lapsLeft:snapshot.forecast?.lapsLeft,at:time) ?? safety.advice(race,at:time)
        snapshot.racePlan = racePlanner.current(race).map { $0.advice(at:Int(race.lap)) }
        snapshot.frontTrend = trends.ahead
        snapshot.rearTrend = trends.behind
        return snapshot
    }

    func askStrategy(_ topic: StrategyTopic, question: String = "Should we attack or conserve?") {
        cancelRequest()
        let time = now
        guard time >= alerts.holdUntil, !voice.inCall else {
            strategyStatus = "Radio busy. Ask again after the call."
            return
        }
        guard let snapshot = situation(at:time) else {
            strategyStatus = "Start the demo or drive in an active race for advice."
            return
        }
        if topic == .explain {
            if let advice, let (old,stamp,previousTopic) = lastAdvice, time-stamp < 15,
               old.compatible(with:snapshot), snapshot.choices(for:previousTopic).contains(where: { $0.move == advice.move }) {
                say(advice.reason,urgent:true)
            } else {
                say("Ask for a fresh strategy call.",urgent:true)
            }
            return
        }
        awaitingLoss = nil
        var pending = StrategyRequest(initial:snapshot,topic:topic,started:time)
        let rank = useAI && snapshot.choices(for:topic).count > 1 && Strategist.available
        pending.ready = !rank
        request = pending
        strategyStatus = rank ? "Comparing options on iPhone…" : "Waiting for a clear radio window"
        guard rank else { return }
        reasoning = Task { @MainActor [weak self] in
            let choice = await Strategist.select(snapshot,topic:topic,question:question)
            guard !Task.isCancelled, let self, self.request?.started == time else { return }
            guard self.now - time < 3 else { return }
            self.request?.selection = choice
            self.request?.ready = true
            self.strategyStatus = "Waiting for a clear radio window"
        }
    }

    private func report(_ result: Advice, for situation: RaceSituation, topic: StrategyTopic, usedAI: Bool) {
        conversation.remember(.strategy(topic),state:situation,move:result.move,at:now)
        if result.call == PitAssessment.lossQuestion {
            awaitingLoss = PitReply(asked:now,topic:topic,situation:situation)
        }
        advice = result
        lastAdvice = (situation,now,topic)
        adviceSource = usedAI ? "On-device AI" : "Local rules"
        score(result,about:topic.rawValue)
        say(result.call)
    }

    // Keep a standing call on screen without repeating it aloud.
    private func show(_ call: Advice, for situation: RaceSituation, topic: StrategyTopic, at time: Double) {
        if advice != call { advice = call }
        lastAdvice = (situation,time,topic)
        if adviceSource != "Local rules" { adviceSource = "Local rules" }
    }

    // The box order in force. Rain decides first, and can overrule a rival's stop.
    private func standingOrder(_ weather: RainCall?) -> (call: Advice, topic: StrategyTopic)? {
        guard tacticalCalls, !locked else { return nil }
        if let weather, weather.advice.move == .box { return (weather.advice,.rain) }
        guard weather?.overridesStop != true else { return nil }
        return rivals.standing(race).map { ($0,.rivalStop) }
    }

    private func updateStrategy(_ time: Double) {
        guard let current = situation(at:time) else {
            if pitAssessment != nil { pitAssessment = nil }
            if tireForecast != nil { tireForecast = nil }
            if safetyCarPlan != nil { safetyCarPlan = nil }
            if rainCall != nil { rainCall = nil }
            if request != nil || advice != nil { resetStrategy() }
            return
        }
        safety.observe(race,lapsLeft:current.forecast?.lapsLeft,at:time)
        let prepared = current.caution || current.inPit ? nil : current.safetyCar
        if safetyCarPlan != prepared { safetyCarPlan = prepared }
        if rainCall != current.weather { rainCall = current.weather }
        if pitAssessment != current.pitAdvice { pitAssessment = current.pitAdvice }
        if let reply = awaitingLoss, !reply.accepts(current,at:time) { awaitingLoss = nil }
        if tireForecast != current.forecast { tireForecast = current.forecast }
        if let (old,stamp,topic) = lastAdvice,
            ([.stop,.rain,.safetyCar,.undercut,.overcut,.traffic].contains(topic) && current.choices(for:topic).first?.call != advice?.call) ||
            ((topic == .tires || topic == .finish) && old.forecast != current.forecast) || time-stamp >= 15 || !old.compatible(with:current) ||
            (topic == .trendAhead && old.frontTrend != current.frontTrend) ||
            (topic == .trendBehind && old.rearTrend != current.rearTrend) ||
            !current.choices(for:topic).contains(where: { $0.move == advice?.move }) {
            lastAdvice = nil
            advice = nil
            adviceSource = ""
        }
        // Keep the box order up, even as the lap and the cars around us change.
        let standing = current.caution ? nil : standingOrder(current.weather)
        if let standing, lastAdvice == nil || lastAdvice?.2 == standing.topic {
            show(standing.call,for:current,topic:standing.topic,at:time)
        }
        let clear = radioClear(&race,time) != 0 && time >= alerts.holdUntil &&
                    !voice.inCall && pendingLap == nil && UIApplication.shared.applicationState == .active
        // Seconds count for a box order, so it goes ahead of lap calls.
        let orderClear = radioClear(&race,time) != 0 && time >= alerts.holdUntil && (!voice.inCall || routine) &&
                         UIApplication.shared.applicationState == .active
        if let pending = request {
            guard let result = pending.result(at:time,current:current) else {
                cancelRequest()
                strategyStatus = "Race conditions changed or the call expired. Ask again."
                return
            }
            if !pending.ready && time-pending.started >= 3 {
                reasoning?.cancel()
                request?.ready = true
                strategyStatus = "Using local rules"
            }
            guard clear, pending.ready else { return }
            cancelRequest()
            watch.acknowledged(at:time)
            report(result.advice,for:current,topic:pending.topic,usedAI:result.usedAI)
            return
        }
        if tacticalCalls, current.caution, !current.inPit, let call = current.safetyCar {
            if cautionRadio.changed(call.move,wet:current.weather?.wetTires == true,stops:race.stops,at:time,clear:clear) {
                report(call,for:current,topic:.safetyCar,usedAI:false)
            } else if advice != call, lastAdvice == nil || lastAdvice?.2 == .safetyCar {
                show(call,for:current,topic:.safetyCar,at:time)
            }
        }
        if tacticalCalls, !current.caution, !current.inPit,
           let line = rainRadio.next(current.weather,race:race,at:time,clear:clear,order:orderClear,quiet:quiet) {
            watch.acknowledged(at:time)
            if let call = current.weather {
                if call.advice.move == .box {
                    voice.stop()
                    pendingLap = nil
                }
                conversation.remember(.strategy(.rain),state:current,move:call.advice.move,at:time)
                show(call.advice,for:current,topic:.rain,at:time)
            }
            // An order the weather overtook ends as "Stay out", so the debrief drops it.
            score(line.hasPrefix("Stay out. The rain has stopped") ? Advice(.stayOut,"Stay out.","") : current.weather?.advice ?? Advice(.monitor,"",""),
                  about:StrategyTopic.rain.rawValue)
            say(line)
            return
        }
        if tacticalCalls, current.weather?.overridesStop != true, let call = rivals.next(race,plan:safety,at:time,clear:clear,order:orderClear,quiet:quiet) {
            watch.acknowledged(at:time)
            if call.move == .box {
                voice.stop()
                pendingLap = nil
            }
            var answered = current
            answered.rivalStop = call
            report(call,for:answered,topic:.rivalStop,usedAI:false)
            return
        }
        if tacticalCalls, current.weather?.overridesStop != true, let call = planRadio.next(racePlanner.current(race),race:race,clear:clear && time >= strategyAfter && !current.caution &&
                                                    standing == nil,quiet:quiet) {
            watch.acknowledged(at:time)
            report(call,for:current,topic:.racePlan,usedAI:false)
            return
        }
        let fuelClear = clear && time >= strategyAfter && standing == nil
        if tacticalCalls, let call = fuel.next(race,at:time,clear:fuelClear,quiet:quiet) {
            watch.acknowledged(at:time)
            var answered = current
            answered.fuel = call
            report(call,for:answered,topic:.fuel,usedAI:false)
            return
        }
        let canCall = clear && time >= strategyAfter && !quiet && tacticalCalls && !demo &&
                      standing == nil
        if let call = watch.observe(current,at:time,clear:canCall) {
            report(call,for:current,topic:.battle,usedAI:false)
        }
    }

    private func updateLapCall(_ time: Double) {
        guard let pendingLap else { return }
        guard pendingLap.lap == race.lap, time < pendingLap.expires,
              race.caution == 0, race.paused == 0, race.pit == 0 else {
            self.pendingLap = nil
            return
        }
        guard !voice.inCall, time >= alerts.holdUntil, radioClear(&race,time) != 0 else { return }
        self.pendingLap = nil
        let kind = lapRadioKind(&race,time,quiet ? 1 : 0)
        // The game's own plan must not contradict a box order.
        let weather = situation(at:time)?.weather
        if let order = standingOrder(weather)?.call ?? (kind > 0 && tacticalCalls && weather?.overridesStop == true &&
                                                        windowOK(&race,time) != 0 && race.ideal <= race.lap+1 ? weather?.advice : nil) {
            say("Lap \(race.lap), P \(race.pos). " + order.call)
            if let weather, order == weather.advice {
                if order.move == .box { rainRadio.announced(weather.key,race,at:time) }
                score(order,about:StrategyTopic.rain.rawValue)
            }
        } else if kind > 0 {
            answer(kind,urgent:false)
            routine = true
            if windowOK(&race,time) != 0, race.ideal == race.lap {
                let tires = race.ownPlan != 0 && (16...18).contains(race.ownCompound) ? " for "+SafetyCarPlan.name(race.ownCompound) : ""
                score(Advice(.box,"Planned stop this lap"+tires+".",""),about:"plan")
            }
        }
    }
    func askCoach(_ question: CoachQuestion) {
        guard !locked, now >= alerts.holdUntil else { return }
        guard trial != nil else { prompt = "That one is for time trials."; return }
        prompt = question.rawValue
        say(coach.answer(question),urgent:true)
    }

    private func updateCoach(packet: Int, at time: Double) {
        guard coach.observe(race,packet:packet,at:time) else { return }
        trialLog = coach.log
        trialTrack = coach.log
        markLatest(trial:true)
        guard !demo, let folder = LapCoach.shelf else { return }
        let log = coach.log
        trialShelf.async { LapCoach.save(log,to:folder) }
    }
    private func markLatest(trial latest: Bool) {
        if trialIsLatest != latest { trialIsLatest = latest }
        if !demo { UserDefaults.standard.set(latest,forKey:"debrief.trial") }
    }
    private func coachRadio(_ time: Double) {
        guard coach.active else { if trial != nil { trial = nil }; return }
        // The map and corners must belong to the track being driven.
        if trialTrack.key != coach.log.key { trialTrack = coach.log }
        let clear = radioClear(&race,time) != 0 && time >= alerts.holdUntil && !voice.inCall &&
                    UIApplication.shared.applicationState == .active
        if let line = coach.next(clear:clear,quiet:quiet) { say(line) }
        if trial != coach.board { trial = coach.board }
    }

    // Remember a call that was just spoken, so the debrief can judge it.
    private func score(_ call: Advice, about topic: String) {
        if demo { demoScore.called(call,about:topic,race:race,pitEntry:safety.pitEntry,at:now) }
        else { liveScore.called(call,about:topic,race:race,pitEntry:safety.pitEntry,at:now) }
    }
    private func updateReport(packet: Int, event: Int32, at time: Double) {
        if demo {
            demoReport.observe(race,packet:packet,event:event,at:time)
            demoScore.observe(race,packet:packet,at:time)
            demoReport.calls = demoScore.calls
            if packet == 2 && (report.laps.count != demoReport.laps.count || report.calls != demoReport.calls) { report = demoReport }
            return
        }
        let prior = liveReport.session
        let driver = liveReport.player
        let count = liveReport.laps.count
        let finished = liveReport.finished
        let calls = liveReport.calls
        liveReport.observe(race,packet:packet,event:event,at:time)
        guard packet == 2 else { return }
        liveScore.observe(race,packet:packet,at:time,saved:liveReport.session == race.uid ? liveReport.calls : nil)
        if liveScore.session == liveReport.session { liveReport.calls = liveScore.calls }
        if pass == .needed { changeRaces { $0.count(liveReport,in:race.uid,of:Int(race.total)) } }
        if prior != liveReport.session || driver != liveReport.player {
            report = liveReport
        }
        guard count != liveReport.laps.count || finished != liveReport.finished || calls != liveReport.calls else { return }
        let moved = count != liveReport.laps.count || finished != liveReport.finished
        if moved { markLatest(trial:false) }
        var snapshot = liveReport
        snapshot.interrupt()
        report = snapshot
        // A call on the opening lap must not clear the last race's debrief.
        if snapshot.hasData || (moved && prior == snapshot.session && driver == snapshot.player) {
            snapshot.saveLatest()
        }
    }

    // Works on a copy, because this runs on every packet and rarely changes anything.
    private func changeRaces(_ change: (inout FreeRaces) -> Bool) {
        var next = races
        guard change(&next) else { return }
        races = next
        FreeRaceShelf().keep(next)
    }

    // A race that has begun is never stopped, so only a session the free races don't
    // cover is locked. The last session still counts while the signal is lost.
    private func updateLock() {
        if pass == .held, !demo { changeRaces { $0.pay(for:session) } }
        let next = pass == .needed && !demo && !races.covers(session)
        guard next != locked else { return }
        locked = next
        if next {
            let mic = handsFree || resumeMic
            silence()
            resetStrategy()
            handsFree = false
            resumeMic = mic
        } else if resumeMic && !demo { handsFree = true }
    }

    #if DEBUG
    func setFreeRaces(_ races: FreeRaces) {
        self.races = races
        FreeRaceShelf().keep(races)
        updateLock()
    }
    #endif

    // The last real race, even while a demo is on screen.
    var savedReport: Debrief {
        var saved = liveReport.hasData ? liveReport : Debrief.loadLatest()
        saved.interrupt()
        return saved
    }

    // Brings back a race from the account unless a newer one has started here.
    func restore(_ latest: Debrief, replacing session: UInt64?) {
        guard latest.hasData, !board.connected || demo, savedReport.session == session else { return }
        liveReport = latest
        latest.saveLatest()
        if !demo { report = latest }
    }

    func stop() {
        liveReport.interrupt()
        resetStrategy()
        if recording { save() }
        timer?.invalidate()
        timer = nil
        prompt = ""
        listener?.cancel()
        listener = nil
        for c in peers.values { c.cancel() }
        peers.removeAll()
        peerSeen.removeAll()
        source = nil
        silence()
        restSpotter()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func start(simulated: Bool = false, strategy: Bool = false, rain wet: Bool = false, timeTrial: Bool = false) {
        stop()
        board = Board()
        callTracker = CallTracker()
        call = .waiting
        race = Race()
        conversation = Conversation()
        pitStrategy = PitStrategy()
        pitAssessment = nil
        pitLoss = 0
        safety = SafetyCarPlan()
        safetyCarPlan = nil
        cautionRadio = CautionRadio()
        rivals = RivalWatch()
        rain = RainPlan()
        rainRadio = RainRadio()
        rainCall = nil
        meter = PitLossMeter()
        // Coming back to the same race keeps the wear measured so far.
        if simulated || demo { racePlanner = RacePlan(); planRadio = PlanRadio() }
        racePlan = nil
        fuel = FuelWatch()
        manualLoss = false
        stint = Stint()
        tireForecast = nil
        gapHistory = GapHistory()
        last = 0
        alerts = AlertQueue()
        tick = 0
        strategyDemo = simulated && strategy
        trialDemo = simulated && timeTrial ? TrialDemo() : nil
        coach = LapCoach(folder:simulated ? nil : LapCoach.shelf)
        trial = nil
        trialTrack = TrialLog()
        rainDemo = simulated && wet
        demo = simulated
        loadTrial()
        demoReport = Debrief()
        demoScore = CallScore()
        updateLock()
        if !simulated && !liveReport.hasData { liveReport = Debrief.loadLatest() }
        report = simulated ? demoReport : liveReport
        transcript = []
        prompt = ""
        count = 0
        invalid = 0
        unread = 0
        ip = address()
        state = simulated ? "Demo" : "Opening port"
        status = state
        UIApplication.shared.isIdleTimerDisabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.refresh() }
        if simulated { return }
        do {
            let l = try NWListener(using: .udp, on: 20777)
            listener = l
            l.stateUpdateHandler = { [weak self, weak l] value in
                guard let self, let l, self.listener === l else { return }
                switch value {
                case .ready: self.state = "Listening"
                case .failed(let e), .waiting(let e): self.state = e.localizedDescription
                default: break
                }
            }
            l.newConnectionHandler = { [weak self, weak l] c in
                guard let self, let l, self.listener === l, self.peers.count < 12 else { c.cancel(); return }
                self.peers[ObjectIdentifier(c)] = c
                self.peerSeen[ObjectIdentifier(c)] = self.now
                c.start(queue: .main)
                self.read(c)
            }
            l.start(queue: .main)
        } catch { state = error.localizedDescription }
    }
    // The last time trial driven, or nothing yet while a demo runs.
    private func loadTrial() {
        trialLog = nil
        trialIsLatest = demo ? trialDemo != nil : UserDefaults.standard.bool(forKey:"debrief.trial")
        guard !demo else { return }
        trialShelf.async { [weak self] in
            let saved = LapCoach.latest(in:LapCoach.shelf)
            DispatchQueue.main.async {
                guard let self, !self.demo, self.trialLog == nil else { return }
                self.trialLog = saved
            }
        }
    }
    func read(_ c: NWConnection) {
        c.receiveMessage { [weak self, weak c] data, _, _, error in
            guard let self, let c, self.peers[ObjectIdentifier(c)] != nil else { return }
            let key = ObjectIdentifier(c)
            self.peerSeen[key] = self.now
            self.expireSignal(self.now)
            if let data, self.source == nil || self.source == key {
                if self.consume(data) { self.source = key }
            }
            if error == nil { self.read(c) }
            else { self.releasePeer(key) }
        }
    }
    private func releasePeer(_ key: ObjectIdentifier) {
        peers.removeValue(forKey:key)?.cancel()
        peerSeen.removeValue(forKey:key)
        if source == key { source = nil }
    }
    private func expireSignal(_ time: Double) {
        guard last > 0, time-last >= 3 else { return }
        silence()
        last = 0
        resetStrategy()
        source = nil
        liveReport.interrupt()
        coach.interrupt()
        trial = nil
        race = Race()
        conversation = Conversation()
        pitStrategy = PitStrategy()
        pitAssessment = nil
        pitLoss = 0
        racePlan = nil
        safetyCarPlan = nil
        rainCall = nil
        stint = Stint()
        tireForecast = nil
        gapHistory = GapHistory()
        alerts = AlertQueue()
        if state == "Listening" { state = "Signal lost" }
    }
    private func deliver(_ event: Int32, at time: Double) {
        let code = nextAlert(&alerts,&race,event,time)
        guard code > 0 else { return }
        // One transmission for the hazard and the decision. Seconds matter here.
        if code == FULL_SC || code == VIRTUAL_SC, tacticalCalls,
           let snapshot = situation(at:time), let call = snapshot.safetyCar, !snapshot.inPit {
            cautionRadio.announced(call.move,wet:snapshot.weather?.wetTires == true,stops:race.stops)
            if let weather = snapshot.weather, weather.advice.move == .box { rainRadio.announced(weather.key,race,at:time) }
            score(call,about:StrategyTopic.safetyCar.rawValue)
            say((code == FULL_SC ? "Safety car. " : "Virtual safety car. ") + call.call,urgent:true)
            conversation.remember(.strategy(.safetyCar),state:snapshot,move:call.move,at:time)
            show(call,for:snapshot,topic:.safetyCar,at:time)
            return
        }
        if code == FULL_SC || code == VIRTUAL_SC { cautionRadio = CautionRadio() }
        if code == RETURN_SC || code == END_VSC, !locked, race.pit == 0,
           situation(at:time)?.safetyCar?.move != .box, cautionRadio.withdraw(stops:race.stops) {
            say((code == RETURN_SC ? "Safety car coming in." : "Virtual safety car ending.") + " Stay out.",urgent:true)
            score(Advice(.stayOut,"Stay out.",""),about:StrategyTopic.safetyCar.rawValue)
            return
        }
        answer(code,urgent:true)
    }
    // Prefer the driver's own figure, then this race, then the last race at this track.
    private func updatePitLoss(packet: Int, at time: Double) {
        guard packet == 2, !demo else { return }
        if race.pitLossMS == 0 { manualLoss = false }
        let key = "pitLoss.track.\(race.trackId)"
        let known = fresh(&race,1,time) != 0 && race.trackId >= 0
        if meter.observe(race,at:time), known, let loss = meter.loss {
            UserDefaults.standard.set(loss,forKey:key)
        }
        guard !manualLoss, let loss = meter.loss ?? (known ? UserDefaults.standard.object(forKey:key) as? Int : nil),
              Int(race.pitLossMS) != loss else { return }
        setPitLoss(&race,Int32(loss))
    }
    @discardableResult func consume(_ data: Data) -> Bool {
        let time = now
        let event = data.withUnsafeBytes { raw -> Int32 in
            feed(&race,raw.bindMemory(to: UInt8.self).baseAddress,Int32(data.count),time)
        }
        if event < 0 {
            invalid += 1
            unread += 1
            state = "Check UDP format • select 2025 or 2026"
        }
        guard event > 0 else { return false }
        count += 1
        unread = 0
        last = time
        state = "Listening"
        // Tire slip only matters to the coach. Leave it out of race recordings.
        if recording, race.timeTrial != 0 || data[data.startIndex+6] != 13 {
            var ms = UInt32(truncatingIfNeeded: UInt64((time-began)*1000)).littleEndian
            var size = UInt16(data.count).littleEndian
            withUnsafeBytes(of: &ms) { capture.append(contentsOf: $0) }
            withUnsafeBytes(of: &size) { capture.append(contentsOf: $0) }
            capture.append(data)
            if capture.count >= 65536 { flushCapture() }
            if savedBytes >= 400000000 { save() }
        }
        if !demo && session != race.uid { session = race.uid; updateLock() }
        guard !locked else { return true }
        let packet = Int(data[data.startIndex+6])
        updateCoach(packet:packet,at:time)
        if packet == 0 && event == ACCEPT { watchSides(time); return true }
        updateReport(packet:packet,event:event,at:time)
        fuel.observe(race,packet:packet,event:event,at:time)
        stint.observe(race,packet:packet,event:event,at:time)
        pitStrategy.observe(race,packet:packet,event:event,at:time)
        updatePitLoss(packet:packet,at:time)
        rivals.observe(race,packet:packet,event:event,at:time)
        rain.observe(race,packet:packet,at:time)
        if let entry = rivals.pitEntry { safety.pitEntry = entry }
        racePlanner.observe(race,packet:packet,needsChange:safety.needsChange(race),from:safety.boxLap(race),at:time)
        racePlanner.apply(to:&race)
        let planned = racePlanner.current(race)
        if racePlan != planned { racePlan = planned }
        if Int(race.pitLossMS)/1000 != pitLoss { pitLoss = Int(race.pitLossMS)/1000 }
        if event == CANCEL_CALL || event == FULL_SC || event == VIRTUAL_SC || event == RED_FLAG {
            gapHistory = GapHistory()
            conversation = Conversation()
        } else if packet == 2 {
            gapHistory.record(race,at:time)
        }
        if event == CANCEL_CALL { silence(); resetStrategy() }
        if event >= 4 && event <= 10 { resetStrategy() }
        deliver(event,at:time)
        if event == 2 {
            pendingLap = (race.lap,time + 5)
        }
        return true
    }
    func refresh() {
        if let trialDemo {
            // Two frames for each tick of the display.
            for frame in 2*tick..<2*tick+2 { for packet in trialDemo.packets(frame) { consume(packet) } }
            tick += 1
        } else if demo && tick < (rainDemo ? 1020 : strategyDemo ? 580 : 360) {
            var bytes = [UInt8](repeating:0,count:1460)
            for id: Int32 in [1,6,7,10,11,12,2,0,3] {
                let n = rainDemo ? rainPacket(Int32(tick),id,&bytes,1460)
                      : strategyDemo ? strategyPacket(Int32(tick),id,&bytes,1460)
                                     : demoPacket(Int32(tick),id,&bytes,1460)
                if n > 0 { consume(Data(bytes.prefix(Int(n)))) }
            }
            tick += 1
        }
        let time = now
        if time-lastIPCheck > 4 {
            ip = address()
            lastIPCheck = time
        }
        spotter.expire(at:time)
        if alongside != spotter.side { alongside = spotter.side }
        if armedUntil > 0, time >= armedUntil { armedUntil = 0; voice.disarm() }
        diagnostics = "\(count) accepted  ·  \(invalid) incompatible"
        // A message about a question that is over must not linger.
        if request == nil, !strategyStatus.isEmpty, time-statusSince >= 6 { strategyStatus = "" }
        expireSignal(time)
        for (key,seen) in peerSeen where time-seen > 6 { releasePeer(key) }
        if last == 0 {
            updateMic(time)
            status = demo ? "Demo complete" : state
            board = Board()
            updateCall(time)
            return
        }
        if locked {
            pendingLap = nil
            board = Board(race,time,trends:(nil,nil))
            status = "Season pass needed"
            return
        }
        deliver(0,at:time)
        updateStrategy(time)
        updateLapCall(time)
        coachRadio(time)
        updateMic(time)
        board = Board(race,time,trends:gapHistory.changes(at:time))
        board.fuelLow = race.race != 0 && fuel.low(race,at:time)
        updateCall(time)
        status = demo ? "Demo" : (board.connected ? "Live" : "Waiting for lap data")
    }
    // What the race screen shows. Speech keeps its own timing and cooldowns.
    private func updateCall(_ time: Double) {
        // An answer to a question must not take a standing box order off the race screen.
        let current = situation(at:time)
        let order = standingOrder(current?.weather)?.call
        var next = callTracker.observe(board,situation:current,advice:order ?? advice,pit:pitAssessment,
                                       forecast:tireForecast,tactics:tacticalCalls,demo:demo,at:time)
        if let trial, race.paused == 0 { next = trial.call }
        if call != next { call = next }
    }
    func toggle() {
        if recording { save(); return }
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("race-\(UUID().uuidString.prefix(8)).bin")
        do {
            try Data().write(to: url, options: .withoutOverwriting)
            writer = try FileHandle(forWritingTo: url)
            captureName = url.lastPathComponent
            savedBytes = 0
            capture = Data()
            began = now
            recording = true
            note = "Recording locally • 400 MB limit"
        } catch { note = error.localizedDescription }
    }
    private func flushCapture() {
        guard let writer, !capture.isEmpty else { return }
        do {
            try writer.write(contentsOf: capture)
            savedBytes += capture.count
            capture.removeAll(keepingCapacity: true)
        } catch {
            recording = false
            try? writer.close()
            self.writer = nil
            note = "Recording interrupted. " + error.localizedDescription
        }
    }
    func save() {
        flushCapture()
        guard let file = writer else { return }
        recording = false
        writer = nil
        do {
            try file.close()
            note = savedBytes == 0 ? "No packets recorded" : "Files → On My iPhone → Apex → " + captureName
        } catch { note = error.localizedDescription }
    }
}

@main struct ApexApp: App {
    @StateObject private var radio = Radio()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Dashboard(radio: radio)
                .onAppear {
                    radio.voice.start()
                    guard radio.timer == nil else { return }
                    let rehearsal = ProcessInfo.processInfo.arguments.contains("--strategy-demo")
                    let trial = ProcessInfo.processInfo.arguments.contains("--trial-demo")
                    let wet = ProcessInfo.processInfo.arguments.contains("--rain-demo")
                    radio.start(simulated:rehearsal || wet || trial,strategy:rehearsal,rain:wet,timeTrial:trial)
                }
                .onChange(of: phase) { value in
                    if value == .background { radio.handsFree = false; radio.stop() }
                    if value == .active { radio.voice.start() }
                    if value == .active && radio.timer == nil { radio.start() }
                }
        }
    }
}
