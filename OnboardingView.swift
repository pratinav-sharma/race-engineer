import AuthenticationServices
import SwiftUI
import UIKit

// One question per page. Every wait ends by itself when the game sends data.
struct OnboardingView: View {
    @ObservedObject var radio: Radio
    @ObservedObject var account: AccountStore
    var free: Int?
    var start: SetupStep?
    let finish: () -> Void

    @AppStorage("setup.device") private var deviceName = ""
    @AppStorage("setup.address") private var savedAddress = ""
    @AppStorage("setup.voiced") private var voiced = false
    @AppStorage("setup.welcomed") private var welcomed = false
    @State private var step = SetupStep.welcome
    @State private var forward = true
    @State private var begun = false
    @State private var slow = false
    @State private var wheel = false
    @State private var email = ""
    @State private var code = ""
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.openURL) private var openURL

    private var device: Device { Device(rawValue:deviceName) ?? .ps5 }
    private var live: Bool { radio.board.connected && !radio.demo }

    var body: some View {
        ZStack {
            if begun {
                page.id(step).transition(Motion.page(forward:forward,still:still))
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .foregroundColor(Palette.white)
        .onAppear {
            guard !begun else { return }
            step = start ?? .first(accounts:account.available,signedIn:account.signedIn,welcomed:welcomed,
                                   device:Device(rawValue:deviceName),address:savedAddress)
            begun = true
            arrived(live)
        }
        .onChange(of:live) { arrived($0) }
        // The game may already be sending when a page opens, such as after signing in.
        .onChange(of:step) { _ in arrived(live) }
        .task(id:step) {
            slow = false
            guard step == .steps || step == .ready || step == .connected else { return }
            // Hands are on the wheel by now, so the last page moves on too.
            try? await Task.sleep(nanoseconds:step == .connected ? 10_000_000_000 : 45_000_000_000)
            guard !Task.isCancelled else { return }
            if step == .connected { if !wheel { finish() } } else { withAnimation(Motion.quick) { slow = true } }
        }
    }

    private func go(_ next: SetupStep) {
        forward = next.rawValue >= step.rawValue
        typing = false
        account.problem = ""
        // The outgoing page needs the new direction before the change starts.
        DispatchQueue.main.async {
            withAnimation(still ? .easeOut(duration:0.15) : Motion.slide) { step = next }
        }
    }

    private func arrived(_ live: Bool) {
        guard live else { return }
        switch step.arrival {
        case .wait: break
        case .race: finish()
        case .celebrate:
            Haptics.success()
            go(.connected)
        }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: welcome
        case .email: emailPage
        case .code: codePage
        case .device: devicePage
        case .voice: VoiceStep(voice:radio.voice,play:{ radio.playSample($0) },back:{ go(.device) }) {
            voiced = true
            go(live ? .connected : .steps)
        }
        case .steps: stepsPage
        case .help: helpPage
        case .ready: readyPage
        case .connected: connectedPage
        }
    }

    // MARK: Account

    private var welcome: some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:14) {
                Text("APEX RADIO").font(.display(24,.black)).accessibilityLabel("Apex Radio")
                HeadlineText(text:"Your race engineer, in your ear",largest:84)
                Text("Live strategy calls for F1 25, spoken while you drive.").font(.text(18,.semibold))
                    .fixedSize(horizontal:false,vertical:true)
            }
            .padding(.horizontal,20).padding(.top,8).padding(.bottom,60)
            .background(FieldBackground(kind:.box).ignoresSafeArea(edges:.top))
            VStack(spacing:12) {
                if account.available {
                    if account.config?.apple == true {
                        SignInWithAppleButton(.continue) { account.prepare($0) } onCompletion: { result in
                            Task { if await account.finish(result) { signedIn() } }
                        }
                        .signInWithAppleButtonStyle(.white).frame(height:54).disabled(account.busy)
                    }
                    if account.config?.email == true {
                        Button("Continue with email") { go(.email) }.buttonStyle(QuietButton(wide:true))
                    }
                    problem
                } else {
                    Button("Get started") { welcomed = true; go(.device) }.buttonStyle(PrimaryButton())
                }
                Button("Try the 58s demo first") { radio.start(simulated:true,strategy:true) }.buttonStyle(LinkButton())
            }.padding(.horizontal,20).padding(.vertical,12)
        }
    }

    @ViewBuilder private var problem: some View {
        if !account.problem.isEmpty {
            Label(account.problem,systemImage:"exclamationmark.triangle").font(.text(14,.semibold))
                .foregroundColor(Palette.amber).frame(maxWidth:.infinity,alignment:.leading)
                .transition(.opacity)
        }
    }

    private var emailPage: some View {
        SetupPage(back:{ go(.welcome) }) {
            headline("What’s your email?")
            note(account.testCode == nil ? "We’ll send a 6-digit code. There’s no password to remember."
                                         : "Test build: no email is sent, so any address works.")
            TextField("you@example.com",text:$email)
                .keyboardType(.emailAddress).textContentType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.send).onSubmit(sendCode).focused($typing)
                .font(.text(19)).padding(.horizontal,14).frame(height:56)
                .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel))
                .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(typing ? Palette.white : Palette.edge,lineWidth:2))
                .accessibilityLabel("Email")
            Button(account.busy ? "Sending" : "Send my code",action:sendCode).buttonStyle(PrimaryButton())
                .disabled(account.busy || !AccountAPI.looksLikeEmail(email))
            problem
        }.onAppear { typing = true }
    }

    private func sendCode() {
        email = email.trimmingCharacters(in:.whitespaces)
        guard AccountAPI.looksLikeEmail(email) else { return }
        Task { if await account.sendCode(to:email) { code = ""; if step == .email { go(.code) } } }
    }

    private var codePage: some View {
        SetupPage(back:{ go(.email) }) {
            headline("Enter your code")
            note(account.testCode.map { "Test build: enter \($0)." } ?? "Sent to \(email).")
            ZStack {
                // One real field keeps paste and code suggestions working.
                TextField("",text:$code).keyboardType(.numberPad).textContentType(.oneTimeCode).focused($typing)
                    .foregroundColor(.clear).accentColor(.clear).frame(height:68).accessibilityLabel("6-digit code")
                HStack(spacing:8) {
                    ForEach(0..<6,id:\.self) { i in
                        let digits = Array(code)
                        Text(i < digits.count ? String(digits[i]) : "").font(.display(42,.black))
                            .frame(maxWidth:.infinity).frame(height:68)
                            .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel))
                            .overlay(RoundedRectangle(cornerRadius:6)
                                .strokeBorder(i <= digits.count ? Palette.white : Palette.edge,lineWidth:2))
                    }
                }.allowsHitTesting(false).accessibilityHidden(true).animation(Motion.quick,value:code)
            }
            note(account.busy ? "Checking your code." : "It continues by itself after the last digit. You’ll stay signed in on this iPhone.")
            problem
            Button("Send a new code",action:sendCode).buttonStyle(LinkButton()).disabled(account.busy)
        }
        .onAppear { typing = true }
        .onChange(of:code) { value in
            let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
            guard digits == value else { code = digits; return }
            guard digits.count == 6 else { return }
            Task { if await account.verify(email:email,code:digits) { signedIn() } else { code = "" } }
        }
    }

    private func signedIn() {
        Haptics.success()
        welcomed = true
        let next = SetupStep.first(accounts:true,signedIn:true,welcomed:true,device:Device(rawValue:deviceName),address:savedAddress)
        go(next)
    }

    // MARK: Device

    private var devicePage: some View {
        SetupPage {
            headline("What do you race on?")
            note("Your phone becomes the race engineer for this device. You can change it later.")
            ForEach(Device.allCases,id:\.self) { item in
                Button {
                    if deviceName != item.rawValue { savedAddress = "" }
                    deviceName = item.rawValue
                    go(.afterDevice(live:live,voiceChosen:voiced,voices:radio.voice.natural.state != .unsupported))
                } label: {
                    HStack {
                        Text(item.rawValue).font(.display(40,.black))
                        Spacer()
                        Image(systemName:"chevron.right").font(.system(size:20,weight:.bold)).accessibilityHidden(true)
                    }.padding(.horizontal,18).frame(minHeight:92)
                        .background(RoundedRectangle(cornerRadius:6).fill(Palette.raised)).contentShape(Rectangle())
                }.buttonStyle(PressStyle())
            }
        } footer: {
            Button("Try the 58s demo") { radio.start(simulated:true,strategy:true) }.buttonStyle(QuietButton(wide:true))
        }
    }

    private var stepsPage: some View {
        SetupPage(change:{ go(.device) }) {
            headline("Set up your \(device.rawValue)")
            numbered(1,"Open Settings, then Telemetry Settings") {}
            numbered(2,"Type in this phone’s address") { AddressCard(address:radio.ip) }
            numbered(3,"Match these settings") {
                Panel {
                    SettingRow(name:"UDP Telemetry",value:"On")
                    SettingRow(name:"UDP Broadcast Mode",value:"Off")
                    SettingRow(name:"UDP Send Rate",value:"20 Hz")
                    SettingRow(name:"UDP Format",value:"2025 or 2026",last:true)
                }
            }
            numbered(4,"Start any session and drive") {}
        } footer: {
            waiting
            Button(slow ? "Nothing yet? Check these" : "It isn’t connecting") { go(.help) }.buttonStyle(LinkButton())
        }
    }

    private var helpPage: some View {
        SetupPage(change:{ go(.device) }) {
            headline("Nothing from your \(device.rawValue) yet")
            if radio.wrongFormat {
                check("Change the UDP Format","Data is arriving in a format Apex can’t read. Set UDP Format to 2025 or 2026.",urgent:true)
            }
            check("Same home network?",device.network)
            check("Is the address still \(radio.ip)?","Your phone’s address can change. Compare every number with the game.")
            check("Are you on track?","The game sends data once a session has started, not from the main menu.")
            check("Local Network allowed?","Apex needs this permission to hear the game.")
            Button("Open iPhone Settings") {
                if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
            }.buttonStyle(QuietButton(wide:true))
        } footer: {
            waiting
            Button("Back to the steps") { go(.steps) }.buttonStyle(LinkButton())
        }
    }

    private var readyPage: some View {
        let changed = !savedAddress.isEmpty && radio.ip != savedAddress && radio.ip.contains(".")
        return SetupPage(change:{ go(.device) }) {
            if changed {
                Label("One change needed",systemImage:"exclamationmark.triangle").font(.text(16,.bold)).foregroundColor(Palette.amber)
                headline("Your phone’s address changed")
                note("In the game, open Settings, then Telemetry Settings, and type in the new one. Nothing else changes.")
                AddressCard(address:radio.ip)
                note("It was \(savedAddress) last time.")
            } else {
                HeadlineText(text:"Ready for your \(device.rawValue)",largest:76).frame(height:200)
                note("Start any session and your race screen opens by itself.")
                AddressCard(address:radio.ip)
            }
        } footer: {
            waiting
            Button(slow ? "Nothing yet? Check these" : "Show the setup steps") { go(slow ? .help : .steps) }.buttonStyle(LinkButton())
        }
    }

    private var connectedPage: some View {
        SetupPage {
            CheckMark().padding(.top,60)
            HeadlineText(text:"\(device.rawValue) connected",largest:72).frame(height:140)
            if live { note("Format \(String(radio.board.season)). \(radio.board.position), lap \(radio.board.lap).") }
            if let free, free > 0 {
                Panel {
                    RacePips(left:free)
                    Text(free == FreeRaces.limit ? "3 free races, everything unlocked" : free == 1 ? "1 free race left" : "\(free) free races left").font(.text(17,.bold))
                    Text("No card needed. A race counts once you pass half distance. Practice, qualifying and the demo don’t use one up.")
                        .font(.text(14)).foregroundColor(Palette.muted)
                }
            }
            if !radio.handsFree {
                Panel {
                    Text("Talk to your engineer while you drive").font(.text(17,.bold))
                    note("Ask “gap behind” or “should we pit?” without letting go of the controls. Audio stays on this iPhone.")
                    Button("Turn on hands-free radio") { radio.handsFree = true; finish() }.buttonStyle(PrimaryButton())
                    if radio.talkButton == nil {
                        Button("Use a button on my wheel instead") { wheel = true }.buttonStyle(LinkButton())
                    }
                }
            }
        } footer: {
            Button("Go to race",action:finish).buttonStyle(QuietButton(wide:true))
        }
        .sheet(isPresented:$wheel,onDismiss:finish) { TalkPage(radio:radio) }
    }

    // MARK: Pieces

    private func headline(_ text: String) -> some View {
        // Two lines at the design size. Short titles sit on one.
        HeadlineText(text:text,largest:46).frame(height:text.count > 19 ? 84 : 42)
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.text(16)).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
    }
    private func numbered<Content: View>(_ n: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment:.top,spacing:12) {
            Text("\(n)").font(.display(19,.black)).foregroundColor(Palette.carbon).frame(width:28,height:28)
                .background(Circle().fill(Palette.white))
            VStack(alignment:.leading,spacing:8) {
                Text(title).font(.text(16,.bold)).frame(minHeight:28)
                content()
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    private func check(_ title: String, _ detail: String, urgent: Bool = false) -> some View {
        Panel {
            Text(title).font(.text(16,.bold)).foregroundColor(urgent ? Palette.amber : Palette.white)
            Text(detail).font(.text(14)).foregroundColor(Palette.muted)
        }
    }
    private var waiting: some View {
        HStack(spacing:12) {
            PulseRing()
            VStack(alignment:.leading,spacing:0) {
                Text(radio.wrongFormat ? "Set UDP Format to 2025 or 2026" : "Waiting for your \(device.rawValue)").font(.text(16,.bold))
                Text(radio.state == "Listening" || radio.wrongFormat ? "This screen moves on by itself." : radio.state)
                    .font(.text(14)).foregroundColor(Palette.muted)
            }
            Spacer(minLength:0)
        }
        .padding(.horizontal,14).frame(minHeight:64)
        .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Palette.muted,lineWidth:2))
        .accessibilityElement(children:.combine)
    }
}

// Hugh is picked already, so one tap moves on.
struct VoiceStep: View {
    let voice: EngineerVoice
    @ObservedObject private var natural: NaturalVoice
    let play: (String) -> Void
    let back: () -> Void
    let next: () -> Void

    init(voice: EngineerVoice, play: @escaping (String) -> Void, back: @escaping () -> Void, next: @escaping () -> Void) {
        self.voice = voice
        natural = voice.natural
        self.play = play
        self.back = back
        self.next = next
    }

    var body: some View {
        SetupPage(back:back) {
            HeadlineText(text:"Who’s on your radio?",largest:46).frame(height:84)
            Text("Tap a name to hear it. You can change it later on the Radio tab.").font(.text(16)).foregroundColor(Palette.muted)
                .fixedSize(horizontal:false,vertical:true)
            VoiceList(voice:voice,play:play)
        } footer: {
            Button("Race with "+(NaturalSpeaker.all.first { $0.id == natural.speaker }?.name ?? ""),action:done).buttonStyle(PrimaryButton())
        }
    }

    private func done() {
        if !voice.sampling.isEmpty { voice.stop() }
        next()
    }
}

// Shared frame: content scrolls on small phones and the footer stays in reach.
struct SetupPage<Content: View, Footer: View>: View {
    var back: (() -> Void)?
    var change: (() -> Void)?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("APEX RADIO").font(.display(24,.black)).accessibilityLabel("Apex Radio")
                Spacer()
                if let back { Button("Back",action:back).buttonStyle(LinkButton(line:false)) }
                if let change { Button("Change device",action:change).buttonStyle(LinkButton(line:false)) }
            }.frame(height:44).padding(.horizontal,20)
            ScrollView {
                VStack(alignment:.leading,spacing:14) { content }
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.vertical,8)
            }
            VStack(spacing:4) { footer }.padding(.horizontal,20).padding(.bottom,8)
        }
    }
}

extension SetupPage where Footer == EmptyView {
    init(back: (() -> Void)? = nil, change: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(back:back,change:change,content:content) { EmptyView() }
    }
}

struct AddressCard: View {
    let address: String
    var body: some View {
        HStack(alignment:.top) {
            VStack(alignment:.leading,spacing:0) {
                Text("UDP IP Address").font(.text(13,.semibold))
                Text(address).font(.display(37,.black)).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled)
                    .frame(height:44)
            }
            Spacer(minLength:8)
            VStack(alignment:.leading,spacing:0) {
                Text("UDP Port").font(.text(13,.semibold))
                Text("20777").font(.display(37,.black)).lineLimit(1).frame(height:44)
            }
        }
        .foregroundColor(Palette.carbon).padding(.horizontal,12).padding(.vertical,8)
        .background(RoundedRectangle(cornerRadius:6).fill(Palette.white))
    }
}

struct SettingRow: View {
    let name: String, value: String
    var last = false
    var body: some View {
        VStack(spacing:6) {
            HStack {
                Text(name).font(.text(15))
                Spacer()
                Text(value).font(.display(20,.bold)).frame(height:26)
            }
            if !last { Rectangle().fill(Palette.line).frame(height:1) }
        }.accessibilityElement(children:.combine)
    }
}

struct PulseRing: View {
    @State private var out = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            Circle().strokeBorder(Palette.white,lineWidth:3)
            if !still {
                Circle().strokeBorder(Palette.white,lineWidth:2).scaleEffect(out ? 2.1 : 1).opacity(out ? 0 : 0.7)
                    .animation(.easeOut(duration:1.4).repeatForever(autoreverses:false),value:out)
            }
        }.frame(width:16,height:16).onAppear { out = true }.accessibilityHidden(true)
    }
}

struct CheckMark: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var still
    private struct Tick: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to:CGPoint(x:r.minX+r.width*0.08,y:r.midY))
            p.addLine(to:CGPoint(x:r.minX+r.width*0.36,y:r.minY+r.height*0.8))
            p.addLine(to:CGPoint(x:r.maxX-r.width*0.06,y:r.minY+r.height*0.16))
            return p
        }
    }
    var body: some View {
        Tick().trim(from:0,to:drawn || still ? 1 : 0)
            .stroke(Palette.green,style:StrokeStyle(lineWidth:9,lineCap:.round,lineJoin:.round))
            .frame(width:78,height:70)
            .onAppear { withAnimation(.easeOut(duration:0.45).delay(0.2)) { drawn = true } }
            .accessibilityHidden(true)
    }
}
