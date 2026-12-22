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
    @Published var muted = false { didSet { if muted { silence() } } }
    @Published var recording = false
    @Published var note = ""
    let voice = AVSpeechSynthesizer()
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
    @Published private(set) var listening = false
    @Published private(set) var authorizing = false
    private var permissionGeneration = 0
    @Published var handsFree = false {
        didSet {
            pauseMic()
            prompt = ""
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
    private var addressUntil = 0.0
    private var micAfter = 0.0
    private var pendingLap: (lap: Int32, expires: Double)?
    private lazy var engineerVoice = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language.hasPrefix("en-") && $0.gender == .male }
        .max { $0.quality.rawValue < $1.quality.rawValue }
        ?? AVSpeechSynthesisVoice(language: "en-GB")
    @Published var transcript = [String]()
    @Published var diagnostics = ""
    @Published var prompt = ""
    private let commands = Commands()
    private var tick = 0
    private var count = 0
    private var invalid = 0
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
    func silence() {
        pendingLap = nil
        voice.stopSpeaking(at: .immediate)
        pauseMic()
        micAfter = now + 0.4
    }
    func say(_ message: String, urgent: Bool = false) {
        guard !message.isEmpty else { return }
        if urgent { silence() }
        if !urgent && voice.isSpeaking { return }
        transcript.insert(message, at: 0)
        if transcript.count > 5 { transcript.removeLast() }
        guard !muted else { return }
        do {
            pauseMic()
            micAfter = now + 0.6
            let audio = AVAudioSession.sharedInstance()
            if !handsFree { try audio.setCategory(.playback, options: [.mixWithOthers]) }
            try audio.setActive(true)
            let u = AVSpeechUtterance(string: message)
            u.voice = engineerVoice
            voice.speak(u)
        } catch { note = error.localizedDescription }
    }
    func answer(_ kind: Int32, urgent: Bool) {
        var buf = [CChar](repeating: 0, count: 256)
        let time = now
        if radioLine(&race,kind,time,&buf,256) > 0 {
            say(String(cString: buf),urgent: urgent)
        }
    }
    private func canListen(_ time: Double) -> Bool {
        handsFree && !authorizing && timer != nil && UIApplication.shared.applicationState == .active &&
        race.race != 0 && race.paused == 0 && fresh(&race,1,time) != 0 && fresh(&race,2,time) != 0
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
        guard !listening, time >= max(micAfter,commands.retryAt), time >= alerts.holdUntil else { return }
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
            case .micOff: self.handsFree = false
            case .wake:
                self.addressUntil = self.now + 5
                self.prompt = "Ready"
            case .quiet:
                self.quiet = true
                self.prompt = "Important calls only"
            case .resume:
                self.quiet = false
                self.prompt = "Normal radio"
            case .ask(let topic):
                self.prompt = topic.title
                self.answer(topic.rawValue,urgent:true)
            }
        }
        listening = commands.isRunning
    }

    private func updateLapCall(_ time: Double) {
        guard let pendingLap else { return }
        guard pendingLap.lap == race.lap, time < pendingLap.expires,
              race.caution == 0, race.paused == 0, race.pit == 0 else {
            self.pendingLap = nil
            return
        }
        guard !voice.isSpeaking, time >= alerts.holdUntil, radioClear(&race,time) != 0 else { return }
        self.pendingLap = nil
        let kind = lapRadioKind(&race,time,quiet ? 1 : 0)
        if kind > 0 { answer(kind,urgent:false) }
    }
    func stop() {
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
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func start(simulated: Bool = false) {
        stop()
        board = Board()
        race = Race()
        last = 0
        alerts = AlertQueue()
        tick = 0
        demo = simulated
        transcript = []
        prompt = ""
        count = 0
        invalid = 0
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
        source = nil
        race = Race()
        alerts = AlertQueue()
        if state == "Listening" { state = "Signal lost" }
    }
    private func deliver(_ event: Int32, at time: Double) {
        let code = nextAlert(&alerts,&race,event,time)
        if code > 0 { answer(code,urgent:true) }
    }
    @discardableResult func consume(_ data: Data) -> Bool {
        let time = now
        let event = data.withUnsafeBytes { raw -> Int32 in
            feed(&race,raw.bindMemory(to: UInt8.self).baseAddress,Int32(data.count),time)
        }
        if event < 0 {
            invalid += 1
            state = "Check UDP format • select 2025"
        }
        guard event > 0 else { return false }
        count += 1
        last = time
        state = "Listening"
        if recording {
            var ms = UInt32(truncatingIfNeeded: UInt64((time-began)*1000)).littleEndian
            var size = UInt16(data.count).littleEndian
            withUnsafeBytes(of: &ms) { capture.append(contentsOf: $0) }
            withUnsafeBytes(of: &size) { capture.append(contentsOf: $0) }
            capture.append(data)
            if capture.count >= 65536 { flushCapture() }
            if savedBytes >= 256000000 { save() }
        }
        if event == 3 { silence() }
        deliver(event,at:time)
        if event == 2 {
            pendingLap = (race.lap,time + 5)
        }
        return true
    }
    func refresh() {
        if demo && tick < 360 {
            var bytes = [UInt8](repeating:0,count:1460)
            for id: Int32 in [1,6,7,10,11,2,3] {
                let n = demoPacket(Int32(tick),id,&bytes,1460)
                if n > 0 { consume(Data(bytes.prefix(Int(n)))) }
            }
            tick += 1
        }
        let time = now
        if time-lastIPCheck > 4 {
            ip = address()
            lastIPCheck = time
        }
        diagnostics = "\(count) accepted  ·  \(invalid) incompatible"
        expireSignal(time)
        for (key,seen) in peerSeen where time-seen > 6 { releasePeer(key) }
        if last == 0 {
            updateMic(time)
            status = demo ? "Demo complete" : state
            board = Board()
            return
        }
        deliver(0,at:time)
        updateLapCall(time)
        updateMic(time)
        board = Board(race,time)
        status = demo ? "Demo" : (board.connected ? "Live" : "Waiting for lap data")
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
            note = "Recording locally • 256 MB limit"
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
                .preferredColorScheme(.dark)
                .onAppear { if radio.timer == nil { radio.start() } }
                .onChange(of: phase) { value in
                    if value == .background { radio.handsFree = false; radio.stop() }
                    if value == .active && radio.timer == nil { radio.start() }
                }
        }
    }
}
