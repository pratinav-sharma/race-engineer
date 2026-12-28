import AVFoundation
import SwiftUI

// One row per voice. A tap picks it and plays a short sample.
struct VoiceList: View {
    @ObservedObject var voice: EngineerVoice
    @ObservedObject private var natural: NaturalVoice
    let play: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    init(voice: EngineerVoice, play: @escaping (String) -> Void) {
        self.voice = voice
        natural = voice.natural
        self.play = play
    }

    var body: some View {
        VStack(spacing:8) {
            ForEach(NaturalSpeaker.all) { item in
                let on = voice.useNatural && natural.speaker == item.id
                let sounding = voice.sampling == item.id
                Button {
                    withAnimation(still ? nil : Motion.quick) {
                        natural.speaker = item.id
                        voice.useNatural = true
                    }
                    play(item.id)
                } label: {
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:0) {
                            Text(item.name).font(.display(26,.black))
                            if !item.style.isEmpty { Text(item.style).font(.text(14)).foregroundColor(Palette.muted) }
                        }
                        Spacer(minLength:8)
                        Image(systemName:sounding ? "speaker.wave.3.fill" : "play.fill")
                            .font(.system(size:18,weight:.bold)).frame(width:28)
                            .foregroundColor(sounding ? Palette.white : Palette.muted).accessibilityHidden(true)
                    }
                    .padding(.horizontal,14).padding(.vertical,6).frame(minHeight:56)
                    .background(RoundedRectangle(cornerRadius:6).fill(on ? Palette.raised : Palette.panel))
                    .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(on ? Palette.white : Color.clear,lineWidth:2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityElement(children:.combine)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint("Picks this voice and plays a sample")
            }
        }
    }
}

// The row on the Radio tab that opens the voice page.
struct VoiceRow: View {
    @ObservedObject var voice: EngineerVoice
    @ObservedObject private var natural: NaturalVoice
    let open: () -> Void

    init(voice: EngineerVoice, open: @escaping () -> Void) {
        self.voice = voice
        natural = voice.natural
        self.open = open
    }

    private var name: String {
        guard voice.useNatural, natural.state != .unsupported else { return "iPhone voice" }
        return NaturalSpeaker.all.first { $0.id == natural.speaker }?.name ?? ""
    }

    var body: some View {
        Button(action:open) {
            HStack(spacing:10) {
                Image(systemName:"waveform").font(.system(size:18,weight:.semibold)).accessibilityHidden(true)
                Text("Engineer voice").font(.text(16,.semibold))
                Spacer(minLength:8)
                Text(name).font(.display(22,.bold))
                Image(systemName:"chevron.right").font(.system(size:14,weight:.bold))
                    .foregroundColor(Palette.muted).accessibilityHidden(true)
            }
            .padding(.horizontal,14).frame(minHeight:56)
            .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel)).contentShape(Rectangle())
        }.buttonStyle(PressStyle())
    }
}

struct VoicePage: View {
    let radio: Radio
    @ObservedObject private var voice: EngineerVoice
    @ObservedObject private var natural: NaturalVoice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    init(radio: Radio) {
        self.radio = radio
        voice = radio.voice
        natural = radio.voice.natural
    }

    private var status: String {
        switch natural.state {
        case .unsupported: return "These voices need iOS 18 or later."
        case .waiting: return "Downloads on Wi-Fi, \(NaturalVoice.downloadMB) MB for all six. The iPhone voice speaks until then."
        case .downloading(let value): return "Downloading, \(Int(value*100)) percent. The iPhone voice speaks until then."
        case .loading: return "Getting the voices ready. The first time can take a minute."
        case .ready: return "Ready. Works without internet."
        case .failed: return "The voices could not be loaded. The iPhone voice is speaking."
        }
    }
    private func label(_ item: AVSpeechSynthesisVoice) -> String {
        let quality = item.quality == .premium ? "Premium" : item.quality == .enhanced ? "Enhanced" : "Standard"
        return "\(item.name) · \(item.language) · \(quality)"
    }
    private var phoneVoice: Bool { !voice.useNatural || natural.state == .unsupported }

    var body: some View {
        Page {
            HStack {
                Text("ENGINEER VOICE").font(.display(38,.black))
                    .accessibilityLabel("Engineer voice").accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(LinkButton(line:false))
            }.padding(.top,12)
            Text(status).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
            if natural.state == .waiting || natural.state == .failed {
                Button(natural.state == .failed ? "Try again" : "Download now") { natural.load() }.buttonStyle(QuietButton(wide:true))
            }
            if natural.state != .unsupported {
                VoiceList(voice:voice) { radio.playSample($0) }
                Button { voice.useNatural = false } label: {
                    HStack {
                        Text("iPhone voice").font(.text(16,.semibold))
                        Spacer()
                        if phoneVoice { Image(systemName:"checkmark").font(.system(size:16,weight:.bold)).accessibilityHidden(true) }
                    }.padding(.horizontal,14).frame(minHeight:50)
                        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(phoneVoice ? Palette.white : Palette.edge,lineWidth:phoneVoice ? 2 : 1))
                        .contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(phoneVoice ? .isSelected : [])
            }
            if phoneVoice { phoneOptions }
            Button("Radio check") { radio.say("Radio check. Loud and clear.",urgent:true) }.buttonStyle(QuietButton(wide:true))
                .disabled(radio.muted)
            if radio.muted { Text("Voice is muted on the Radio tab.").foregroundColor(Palette.muted) }
        }
        .background(Palette.carbon.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of:phase) { value in if value == .active { voice.refresh() } }
        .onDisappear { if !voice.sampling.isEmpty { voice.stop() } }
    }

    private var phoneOptions: some View {
        Panel {
            Picker("iPhone voice",selection:$voice.selected) {
                Text("Automatic").tag("")
                ForEach(voice.voices,id:\.identifier) { Text(label($0)).tag($0.identifier) }
            }.pickerStyle(.menu).labelsHidden()
            Text(voice.current.map(label) ?? "System voice").font(.text(13)).foregroundColor(Palette.muted)
            Toggle("Use offline voice pack",isOn:$voice.usePack)
            if voice.usePack {
                Text(voice.packStatus)
                Text("Put matching MP3s in Files → On My iPhone → Apex → VoicePack. Your iPhone voice handles missing clips and live numbers.")
                    .font(.text(13)).foregroundColor(Palette.muted)
            }
            Button("Refresh voices") { voice.refresh() }.buttonStyle(QuietButton())
        }.tint(Palette.white)
    }
}
