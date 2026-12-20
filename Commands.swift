import Foundation
import AVFoundation
import Speech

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
    static func match(_ input: String) -> Question? {
        let words = input.lowercased().split(whereSeparator: { !$0.isLetter }).map { String($0) }
        var tokens = Set(words)
        if words.joined(separator: " ").contains("e r s") { tokens.insert("ers") }
        let phrases: [(Question,[String])] = [
            (.damage,["damage","wing"]), (.plan,["pit","pits","box","strategy","stop"]),
            (.gaps,["gap","gaps","ahead","behind"]),
            (.tyres,["tire","tires","tyre","tyres","wear","rubber"]),
            (.battery,["battery","ers","energy","charge"]), (.pace,["lap","pace","time","best"]),
            (.status,["position","status","update","report"])
        ]
        return phrases.first(where: { !tokens.isDisjoint(with: $0.1) })?.0
    }
}

// Tap once, speak a short command. No audio files or network transcription.
final class Commands {
    private var engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var generation = 0
    private var tapped = false
    private var heard = ""
    private var callback: ((String,Question?) -> Void)?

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
        heard = ""
    }
    private func finish(_ error: String? = nil) {
        let respond = callback
        let question = Question.match(heard)
        let label = error ?? question?.title ?? "Try a short command like “gap” or tap a topic."
        cancel()
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        respond?(label,error == nil ? question : nil)
    }
    func begin(_ done: @escaping (String,Question?) -> Void) {
        cancel()
        callback = done
        let token = generation
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            finish("English on-device recognition unavailable. Use the topic buttons.")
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
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
            try session.setActive(true)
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
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    if let result { self.heard = result.bestTranscription.formattedString }
                    if result?.isFinal == true || Question.match(self.heard) != nil || error != nil {
                        self.finish()
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now()+4) { [weak self] in
                guard let self, self.generation == token else { return }
                self.finish()
            }
        } catch { finish(error.localizedDescription) }
    }
}
