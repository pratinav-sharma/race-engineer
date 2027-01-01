import SwiftUI

// Setup, then four tabs for the race. Live data always leads to the race screen.
struct Dashboard: View {
    enum Tab: String, CaseIterable {
        case race = "Race", strategy = "Strategy", radio = "Radio", debrief = "Debrief"
        var symbol: String {
            switch self {
            case .race: return "flag"
            case .strategy: return "chart.line.uptrend.xyaxis"
            case .radio: return "mic"
            case .debrief: return "chart.bar"
            }
        }
    }

    private enum Stage { case setup, connection, race, offer }

    @ObservedObject var radio: Radio
    @StateObject private var account = AccountStore()
    @StateObject private var sync = AccountSync()
    @StateObject private var pass = PassStore()
    @AppStorage("pass.offered") private var offered = false
    @AppStorage("setup.address") private var savedAddress = ""
    @State private var tab = Tab.race
    @State private var stage = Stage.setup
    @State private var setupStart: SetupStep?
    @State private var forward = true
    @Namespace private var marks
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { space in
            // On its side the phone is a race display. Other tabs keep their bar.
            let sideways = space.size.width > space.size.height && tab == .race
            ZStack {
                switch stage {
                case .setup:
                    OnboardingView(radio:radio,account:account,free:pass.required ? radio.races.left : nil,start:setupStart) { show(.race) }
                        .transition(leave)
                case .connection:
                    ConnectView(radio:radio,account:account,pass:pass,offer:{ show(.offer) },setUp:{ setupStart = account.available && !account.signedIn ? nil : .device; show(.setup) },
                                leave:{ sync.release(radio); account.signOut() },
                                close:{ show(.race) })
                        .transition(rise)
                case .offer:
                    OfferView(pass:pass) { show(.race) }.transition(rise)
                case .race:
                    VStack(spacing:0) {
                        ZStack { page.id(tab).transition(Motion.page(forward:forward,still:still)) }
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            // The call's color runs up behind the clock. Scrolling pages stay below it.
                            .mask { Rectangle().ignoresSafeArea(edges:tab == .race && !radio.locked ? .all : []) }
                        if !sideways { bar }
                    }.transition(.opacity)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background(Palette.carbon.ignoresSafeArea())
        .preferredColorScheme(stage == .race && tab == .race && !radio.locked && radio.call.kind.light ? .light : .dark)
        .onAppear { sync.start(radio); if radio.demo { stage = .race } }
        .onChange(of:radio.board.connected) { connected in
            guard connected, !radio.demo else { return }
            savedAddress = radio.ip
            if stage == .connection { show(.race) }
        }
        .onChange(of:radio.demo) { running in if running { tab = .race; show(.race) } }
        .onChange(of:phase) { value in if value == .active { save(); Task { await pass.check() } } }
        .onChange(of:account.signedIn) { signedIn in if signedIn { save() } }
        .onChange(of:radio.report.finished) { finished in if finished { save() } }
        .onChange(of:radio.settings) { settings in if sync.changed(settings) { save() } }
        .task { save() }
        .task {
            await pass.start()
            radio.pass = pass.state
        }
        .onChange(of:pass.state) { radio.pass = $0 }
        .onChange(of:pass.active) { active in
            guard active, stage == .offer else { return }
            Haptics.success()
            show(.race)
        }
    }

    // The count waits for the end of a race, because the last one is used up at half distance.
    private var free: Int? {
        guard pass.required, !radio.demo, radio.report.finished || !radio.board.connected else { return nil }
        return radio.races.left
    }

    // Whether the race in the debrief is the one being driven.
    private var reportLive: Bool {
        radio.board.connected && radio.board.racing && !radio.report.finished && radio.board.session == radio.report.session
    }

    private func save() {
        Task {
            await account.renew()
            await sync.run(account,radio)
        }
    }

    private var leave: AnyTransition {
        still ? .opacity : .asymmetric(insertion:.opacity,removal:.move(edge:.leading).combined(with:.opacity))
    }
    private var rise: AnyTransition { still ? .opacity : .move(edge:.bottom).combined(with:.opacity) }

    private func show(_ next: Stage) {
        withAnimation(still ? .easeOut(duration:0.15) : Motion.slide) { stage = next }
    }
    private func select(_ next: Tab) {
        guard next != tab else { return }
        // Offered once by itself, after the player has read their last free debrief.
        if tab == .debrief, let free, free == 0, !offered {
            offered = true
            tab = next
            show(.offer)
            return
        }
        forward = (Tab.allCases.firstIndex(of:next) ?? 0) > (Tab.allCases.firstIndex(of:tab) ?? 0)
        // The outgoing page needs the new direction before the change starts.
        DispatchQueue.main.async {
            withAnimation(still ? .easeOut(duration:0.15) : Motion.slide) { tab = next }
        }
    }

    @ViewBuilder private var page: some View {
        switch tab {
        case .race where radio.locked, .strategy where radio.locked:
            FreeRacesDone(prices:pass.prices,offer:{ show(.offer) },debriefs:{ select(.debrief) },
                          demo:{ radio.start(simulated:true,strategy:true) },connection:{ show(.connection) })
        case .race: RaceView(radio:radio,open:select,connect:{ show(.connection) })
        case .strategy: StrategyView(radio:radio)
        case .radio: RadioView(radio:radio)
        case .debrief:
            DebriefTab(radio:radio) {
                DebriefView(report:radio.report,demo:radio.demo,synced:account.signedIn,live:reportLive,
                            free:free,prices:pass.prices,offer:{ show(.offer) })
            }
        }
    }

    private var bar: some View {
        HStack(spacing:0) {
            ForEach(Tab.allCases,id:\.self) { item in
                let on = item == tab
                Button { select(item) } label: {
                    VStack(spacing:3) {
                        ZStack {
                            Color.clear
                            if on { Rectangle().fill(Palette.white).matchedGeometryEffect(id:"tab",in:marks) }
                        }.frame(height:3)
                        Image(systemName:item.symbol).font(.system(size:19,weight:.semibold)).frame(height:26)
                        Text(item.rawValue).font(.text(12,on ? .bold : .regular))
                    }
                    .foregroundColor(on ? Palette.white : Palette.muted)
                    .frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal,10).padding(.bottom,4)
        .background(Palette.carbon.ignoresSafeArea(edges:.bottom))
        .overlay(alignment:.top) { Rectangle().fill(Palette.line).frame(height:1) }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
