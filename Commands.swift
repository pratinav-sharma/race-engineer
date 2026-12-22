#if os(iOS)
import Foundation
import AVFoundation
import Speech
#endif

enum Question: Int32, CaseIterable {
    case gaps = 20, tyres, plan, battery, pace, damage, status
    var title: String {
        switch self {
        case .gaps: return "Gaps"
        case .tyres: return "Tires"
        case .plan: return "Pit plan"
        case .battery: return "ERS"
        case .pace: return "Lap time"
        case .damage: return "Wing"
        case .status: return "Status"
        }
    }
}

enum RadioIntent: Equatable {
    case ask(Question), quiet, resume, micOff, wake

    // Whole phrases keep engine commentary and unrelated conversation out.
    static func parse(_ input: String, requireEngineer: Bool) -> RadioIntent? {
        var words = input.lowercased().split { !$0.isLetter }.map(String.init)
        if words.first == "hey" { words.removeFirst() }
        let addressed = words.first == "engineer"
        if addressed { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        let phrase = words.joined(separator: " ")
        if phrase == "stop listening" || phrase == "microphone off" { return .micOff }
        guard addressed || !requireEngineer else { return nil }
        switch phrase {
        case "": return addressed ? .wake : nil
        case "quiet", "quiet radio", "important calls only", "less chatter", "shut up",
             "let me drive", "let me concentrate", "you re talking too much": return .quiet
        case "normal radio", "resume updates", "keep me updated", "keep me updated again": return .resume
        case "gap", "gaps", "gap ahead", "gap behind", "what s the gap", "what is the gap",
             "what s the gap ahead", "what s the gap behind", "how far behind is he",
             "how far ahead is he": return .ask(.gaps)
        case "tire", "tires", "tyre", "tyres", "tire wear", "tyre wear", "how are my tires",
             "how are the tires", "how are my tyres", "how are the tyres": return .ask(.tyres)
        case "battery", "battery level", "energy", "ers", "e r s", "how much battery do i have",
             "how s my battery", "what s my battery": return .ask(.battery)
        case "pit plan", "pit window", "planned stop", "when do we pit", "when are we boxing",
             "when are we pitting", "what s the pit plan": return .ask(.plan)
        case "last lap", "last lap time", "lap time", "best lap", "pace", "what was my last lap": return .ask(.pace)
        case "damage", "wing", "front wing", "wing damage", "how s my wing", "any damage": return .ask(.damage)
        case "race update", "position", "status", "race status", "what s my position": return .ask(.status)
        default: return nil
        }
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
    private var requireEngineer = false
    private var failures = 0
    private var started = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private(set) var retryAt = 0.0
    private var callback: ((String?,RadioIntent?) -> Void)?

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
    private func finish(_ error: String? = nil, intent: RadioIntent? = nil) {
        let respond = callback
        cancel()
        respond?(error,intent)
    }
    func begin(requireEngineer: Bool, _ done: @escaping (String?,RadioIntent?) -> Void) {
        self.requireEngineer = requireEngineer
        cancel()
        callback = done
        let token = generation
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            finish("English on-device recognition unavailable. Use the topic buttons.")
            return
        }
        if SFSpeechRecognizer.authorizationStatus() == .authorized &&
           AVAudioSession.sharedInstance().recordPermission == .granted {
            listen(token)
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] permission in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                guard permission == .authorized else { self.finish("Allow Speech Recognition in Settings."); return }
                AVAudioSession.sharedInstance().requestRecordPermission { [weak self] allowed in
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        guard allowed else { self.finish("Allow microphone access in Settings."); return }
                        self.listen(token)
                    }
                }
            }
        }
    }
    private func listen(_ token: Int) {
        guard let recognizer, recognizer.isAvailable else { finish("Speech unavailable. Tap a topic."); return }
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
            req.contextualStrings = Question.allCases.map { $0.title }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
            tapped = true
            engine.prepare()
            try engine.start()
            started = now
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    if error != nil && result == nil {
                        self.failures = self.now - self.started < 2 ? self.failures + 1 : 0
                        self.retryAt = self.now + Double(1 << min(self.failures, 3)) * 0.25
                        if self.failures >= 4 {
                            self.failures = 0
                            self.finish("Speech interrupted. Enable hands-free to retry.")
                        } else { self.finish() }
                        return
                    }
                    guard let result else { return }
                    self.failures = 0
                    self.revision += 1
                    let revision = self.revision
                    let phrase = result.bestTranscription.formattedString
                    let delay = result.isFinal || error != nil ? 0.0 : 0.6
                    DispatchQueue.main.asyncAfter(deadline: .now()+delay) { [weak self] in
                        guard let self, self.generation == token, self.revision == revision else { return }
                        self.finish(intent: RadioIntent.parse(phrase, requireEngineer: self.requireEngineer))
                    }
                }
            }
            // Bound each recognition session even in a silent room.
            DispatchQueue.main.asyncAfter(deadline: .now()+50) { [weak self] in
                guard let self, self.generation == token else { return }
                self.finish()
            }
        } catch { finish(error.localizedDescription) }
    }
}
#endif
