import AVFoundation
import SwiftUI

// Two short tones: the mic is open, and the mic has closed with nothing heard.
final class RadioTones {
    enum Tone { case open, closed }
    // Made on first use. Preparing sound at launch would stop the player's own music.
    private lazy var up = RadioTones.player([880,1320])
    private lazy var down = RadioTones.player([660,440])

    func play(_ tone: Tone) {
        let player = tone == .open ? up : down
        player?.currentTime = 0
        player?.play()
    }

    // Made here so that no sound file has to be loaded in a race.
    private static func player(_ notes: [Double]) -> AVAudioPlayer? {
        let rate = 22050.0, each = 0.055
        var samples = Data()
        for note in notes {
            let count = Int(rate*each)
            for i in 0..<count {
                let edge = min(1,Double(min(i,count-i))/(rate*0.006)) // No clicks.
                let value = Int16(sin(2*Double.pi*note*Double(i)/rate)*edge*9000)
                withUnsafeBytes(of:value.littleEndian) { samples.append(contentsOf:$0) }
            }
        }
        var file = Data()
        func text(_ s: String) { file.append(contentsOf:s.utf8) }
        func word(_ n: Int) { withUnsafeBytes(of:UInt32(n).littleEndian) { file.append(contentsOf:$0) } }
        func half(_ n: Int) { withUnsafeBytes(of:UInt16(n).littleEndian) { file.append(contentsOf:$0) } }
        text("RIFF"); word(36+samples.count); text("WAVEfmt "); word(16); half(1); half(1)
        word(Int(rate)); word(Int(rate)*2); half(2); half(16); text("data"); word(samples.count)
        file.append(samples)
        return try? AVAudioPlayer(data:file,fileTypeHint:AVFileType.wav.rawValue)
    }
}

struct TalkRow: View {
    let button: WheelButton?
    let open: () -> Void
    var body: some View {
        Button(action:open) {
            HStack(spacing:10) {
                Image(systemName:"steeringwheel").font(.system(size:18,weight:.semibold)).accessibilityHidden(true)
                Text("Wheel button").font(.text(16,.semibold))
                Spacer(minLength:8)
                Text(button?.name ?? "Set up").font(.display(22,.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Image(systemName:"chevron.right").font(.system(size:14,weight:.bold))
                    .foregroundColor(Palette.muted).accessibilityHidden(true)
            }
            .padding(.horizontal,14).frame(minHeight:54)
            .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel)).contentShape(Rectangle())
        }.buttonStyle(PressStyle())
    }
}

// Press a button and it is saved. There is nothing to pick from a list.
struct TalkPage: View {
    @ObservedObject var radio: Radio
    @State private var problem = ""
    @State private var shared: WheelButton? // A button the game also uses, waiting for a yes.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var still
    private var live: Bool { radio.board.connected && !radio.demo }

    var body: some View {
        Page {
            HStack {
                Text("WHEEL BUTTON").font(.display(38,.black))
                    .accessibilityLabel("Wheel button").accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(LinkButton(line:false))
            }.padding(.top,12)
            Text("Press a button on your wheel or controller, ask, and hear the answer. Your hands stay where they are.")
                .font(.text(16)).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
            if !problem.isEmpty { permission }
            if let button = radio.talkButton { ready(button) } else { steps }
            if let shared { offer(shared) }
        }
        .animation(still ? nil : Motion.slide,value:radio.talkButton)
        .animation(still ? nil : Motion.quick,value:shared)
        .background(Palette.carbon.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            radio.forgetPress()
            radio.allowTalking { problem = $0 ?? "" }
        }
        .onChange(of:radio.pressed) { heard($0) }
    }

    private func heard(_ button: WheelButton?) {
        guard let button, button != radio.talkButton else { return }
        if button.free { use(button) } else { shared = button }
    }
    private func use(_ button: WheelButton) {
        shared = nil
        radio.setTalkButton(button)
        Haptics.success()
    }

    private var permission: some View {
        Panel {
            Text(problem).font(.text(16,.bold)).foregroundColor(Palette.amber)
            Button("Open iPhone Settings") {
                if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
            }.buttonStyle(QuietButton(wide:true))
        }
    }

    private var steps: some View {
        VStack(alignment:.leading,spacing:16) {
            step(1,"Open the game’s control settings","Settings, then Controls, Vibration and Force Feedback. Edit the controls you race with.")
            step(2,"Give “UDP Action 1” a button","Pick one you don’t use. Any of the 12 UDP actions works.")
            step(3,"Go on track and press it","This page notices and saves it.")
            waiting(live ? "Press your button now" : radio.demo ? "Exit the demo to use your wheel" : "Waiting for the game",
                    live ? "Listening to your wheel or controller." : "Presses arrive once a session has started.")
        }
    }

    private func ready(_ button: WheelButton) -> some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Image(systemName:radio.listening && radio.talking ? "mic.fill" : "checkmark").font(.system(size:24,weight:.bold))
                    .frame(width:30).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:0) {
                    Text(!radio.talking ? button.name : radio.listening ? "Listening" : "One moment").font(.display(27))
                    Text(!radio.talking ? "Your talk button" : radio.listening ? "Ask your question" : "The mic is opening").font(.text(14))
                }
                Spacer(minLength:0)
            }
            .foregroundColor(Palette.carbon).padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(RoundedRectangle(cornerRadius:6).fill(radio.talking && radio.listening ? Palette.white : Palette.green))
            .accessibilityElement(children:.combine)
            Panel {
                Text("Try it").font(.text(17,.bold))
                Text("Press it, wait for the tone and say “battery”. You can also hold it while you talk. Press again to cancel.")
                    .foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
                if !radio.prompt.isEmpty { Text(radio.prompt).foregroundColor(Palette.amber).fixedSize(horizontal:false,vertical:true) }
                if let latest = radio.transcript.first { Text(latest).font(.display(24)).fixedSize(horizontal:false,vertical:true) }
            }
            Text("To change it, press a different button.").foregroundColor(Palette.muted)
            Button("Turn off the wheel button") {
                shared = nil
                radio.setTalkButton(nil)
                radio.forgetPress()
            }.buttonStyle(LinkButton())
        }
    }

    private func offer(_ button: WheelButton) -> some View {
        Panel {
            Text("That was \(button.name)").font(.text(17,.bold))
            Text("It may already do something in the game, and both would happen. A UDP action is safer.")
                .foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
            Button("Use \(button.name) anyway") { use(button) }.buttonStyle(QuietButton(wide:true))
        }.transition(.opacity)
    }

    private func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Text("\(n)").font(.display(19,.black)).foregroundColor(Palette.carbon).frame(width:28,height:28)
                .background(Circle().fill(Palette.white))
            VStack(alignment:.leading,spacing:2) {
                Text(title).font(.text(16,.bold)).frame(minHeight:28)
                Text(detail).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.accessibilityElement(children:.combine)
    }

    private func waiting(_ title: String, _ detail: String) -> some View {
        HStack(spacing:12) {
            PulseRing()
            VStack(alignment:.leading,spacing:0) {
                Text(title).font(.text(16,.bold))
                Text(detail).font(.text(14)).foregroundColor(Palette.muted)
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,14).frame(minHeight:64)
        .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Palette.muted,lineWidth:2))
        .accessibilityElement(children:.combine)
    }
}
