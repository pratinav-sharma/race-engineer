import AVFoundation
import SwiftUI

final class EngineerVoice: ObservableObject {
    // Match only complete calls. Never replace a changing figure or a longer instruction.
    static let clips = [
        "Radio check. Loud and clear.": "radio-check",
        "Safety car.": "safety-car",
        "Virtual safety car.": "virtual-safety-car",
        "Safety car coming in.": "safety-car-in",
        "Virtual safety car ending.": "virtual-safety-car-end",
        "Red flag.": "red-flag",
        "Planned stop this lap.": "stop-this-lap",
        "Planned stop next lap.": "stop-next-lap",
        "Use battery on the next straight.": "attack",
        "Keep battery for defense.": "defend",
        "Save battery this lap.": "recharge",
        "Protect the podium.": "protect",
        "Hold position for now.": "hold"
    ]

    @Published var selected = UserDefaults.standard.string(forKey: "engineerVoiceID") ?? "" {
        didSet { UserDefaults.standard.set(selected, forKey: "engineerVoiceID") }
    }
    @Published var usePack = UserDefaults.standard.bool(forKey: "engineerVoicePack") {
        didSet {
            UserDefaults.standard.set(usePack, forKey: "engineerVoicePack")
            refreshPack()
        }
    }
    @Published private(set) var voices: [AVSpeechSynthesisVoice] = []
    @Published private(set) var packStatus = ""
    private let synth = AVSpeechSynthesizer()
    private var playing: AVAudioPlayer?
    private var players: [String:AVAudioPlayer] = [:]

    init() { refresh() }

    var isSpeaking: Bool { synth.isSpeaking || playing?.isPlaying == true }
    var current: AVSpeechSynthesisVoice? {
        voices.first { $0.identifier == selected } ?? voices.first ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    func refresh() {
        let available = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en-") && $0.gender == .male
        }
        voices = available.sorted {
            if $0.language != $1.language {
                if $0.language == "en-GB" { return true }
                if $1.language == "en-GB" { return false }
            }
            if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
            return $0.name < $1.name
        }
        if !selected.isEmpty && !voices.contains(where: { $0.identifier == selected }) {
            selected = ""
        }

        refreshPack()
    }

    private func refreshPack() {
        // Read the bounded set once so urgent radio calls need no filesystem access.
        players.removeAll()
        let folder = URL.documentsDirectory.appendingPathComponent("VoicePack", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                packStatus = "Use a local VoicePack folder."
                return
            }
        } catch {
            packStatus = "VoicePack unavailable. Using iPhone speech."
            return
        }
        guard usePack else { return }
        for (phrase,id) in Self.clips {
            let file = folder.appendingPathComponent(id + ".mp3")
            players[phrase] = Self.loadClip(file)
        }
        packStatus = "\(players.count) of \(Self.clips.count) clips ready"
    }

    static func loadClip(_ file: URL) -> AVAudioPlayer? {
        guard file.isFileURL, let info = try? file.resourceValues(forKeys: [.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...1_048_576).contains(size),
              let data = try? Data(contentsOf: file),
              let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.mp3.rawValue),
              player.duration > 0, player.duration <= 8 else { return nil }
        return player
    }

    func stop() {
        playing?.stop()
        playing = nil
        synth.stopSpeaking(at: .immediate)
    }

    func speak(_ message: String) throws {
        if usePack, let clip = players[message] {
            clip.currentTime = 0
            if clip.play() {
                playing = clip
                return
            }
        }
        let utterance = AVSpeechUtterance(string: message)
        utterance.voice = current
        synth.speak(utterance)
    }
}

struct VoiceSettings: View {
    @ObservedObject var voice: EngineerVoice
    let preview: () -> Void
    @Environment(\.scenePhase) private var phase

    private func label(_ item: AVSpeechSynthesisVoice) -> String {
        let quality = item.quality == .premium ? "Premium" : item.quality == .enhanced ? "Enhanced" : "Standard"
        return "\(item.name) · \(item.language) · \(quality)"
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Picker("iPhone voice", selection: $voice.selected) {
                    Text("Automatic").tag("")
                    ForEach(voice.voices, id: \.identifier) { item in
                        Text(label(item)).tag(item.identifier)
                    }
                }.pickerStyle(.menu)
                Text(voice.current.map(label) ?? "System voice")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Use offline voice pack", isOn: $voice.usePack)
                if voice.usePack {
                    Text(voice.packStatus).font(.subheadline)
                    Text("Put matching MP3s in Files → On My iPhone → Apex → VoicePack. Your iPhone voice handles missing clips and live numbers.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Radio check", action: preview)
                    Button("Refresh voices") { voice.refresh() }
                }.buttonStyle(.bordered)
            }.padding(.top, 8)
        } label: {
            Label("Engineer voice", systemImage: "waveform")
        }
        #if os(iOS)
        .onChange(of: phase) { value in
            if value == .active { voice.refresh() }
        }
        #endif
    }
}
