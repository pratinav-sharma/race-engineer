import SwiftUI

struct ConnectView: View {
    @ObservedObject var radio: Radio
    @ObservedObject var account: AccountStore
    @ObservedObject var pass: PassStore
    let offer: () -> Void
    let setUp: () -> Void
    let leave: () -> Void
    let close: () -> Void
    @State private var deleting = false
    @State private var confirming = false
    @Environment(\.openURL) private var openURL
    private var b: Board { radio.board }

    var body: some View {
        Page {
            HStack {
                Text("APEX RADIO").font(.display(28,.black)).accessibilityLabel("Apex Radio")
                Spacer()
                Button("Close",action:close).buttonStyle(LinkButton(line:false))
            }
            if radio.demo {
                title("Demo running")
                if radio.strategyDemo {
                    Text("Six simulated laps. On lap four, ask “Undercut”, reply “20 seconds”, then ask “And the other one?”")
                        .foregroundColor(Palette.muted)
                }
                Button("Exit demo and connect game") { radio.start() }.buttonStyle(PrimaryButton())
            } else {
                title(b.connected ? "Game connected" : "Point the game at this phone")
            }
            AddressCard(address:radio.ip)
            Panel {
                SectionLabel("In F1 25, open Telemetry Settings")
                SettingRow(name:"UDP Telemetry",value:"On")
                SettingRow(name:"UDP Broadcast Mode",value:"Off")
                SettingRow(name:"UDP Send Rate",value:"20 Hz")
                SettingRow(name:"UDP Format",value:b.season > 0 && !radio.demo ? "\(b.season)" : "2025 or 2026",last:true)
            }
            HStack(alignment:.top,spacing:12) {
                Image(systemName:b.connected ? "checkmark.circle.fill" : radio.wrongFormat ? "exclamationmark.triangle" : "circle")
                    .font(.system(size:18,weight:.bold))
                    .foregroundColor(b.connected ? Palette.green : radio.wrongFormat ? Palette.amber : Palette.white)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:2) {
                    Text(radio.status).font(.text(16,.bold))
                    Text(help).font(.text(14)).foregroundColor(Palette.muted)
                }
            }.accessibilityElement(children:.combine)
            if !radio.demo {
                Button("Run strategy demo, 58s") { radio.start(simulated:true,strategy:true) }.buttonStyle(PrimaryButton())
                Button("Run time trial demo, 2 min") { radio.start(simulated:true,timeTrial:true) }.buttonStyle(QuietButton(wide:true))
            }
            HStack(spacing:8) {
                Button("36s demo") { radio.start(simulated:true) }
                Button("Rain demo") { radio.start(simulated:true,rain:true) }
                Button("Restart") { radio.start() }
                Button(radio.recording ? "Save" : "Record") { radio.toggle() }.disabled(radio.demo)
            }.buttonStyle(QuietButton(fill:true))
            Button("Set up a device",action:setUp).buttonStyle(QuietButton(wide:true))
            if pass.on { season }
            if account.signedIn {
                HStack {
                    Text((account.testCode == nil ? "" : "Test account: ")+(account.session?.email ?? "Signed in")).font(.text(14)).foregroundColor(Palette.muted).lineLimit(1)
                    Spacer()
                    Button("Sign out") { leave(); setUp() }.buttonStyle(LinkButton())
                }
                Button(deleting ? "Deleting" : "Delete account") { confirming = true }.buttonStyle(LinkButton()).disabled(deleting)
                    .confirmationDialog("Delete your account?",isPresented:$confirming,titleVisibility:.visible) {
                        Button("Delete account",role:.destructive,action:delete)
                        Button("Keep account",role:.cancel) {}
                    } message: {
                        Text("This erases your saved debriefs and settings from your account for good. Your last debrief stays on this iPhone.")
                    }
                if !account.problem.isEmpty { Text(account.problem).font(.text(14)).foregroundColor(Palette.amber) }
            }
            if !radio.note.isEmpty { Text(radio.note).font(.text(14)) }
            Text("Apex \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""), \(radio.diagnostics)")
                .font(.text(13)).foregroundColor(Palette.muted)
        }
    }

    @ViewBuilder private var season: some View {
        Panel {
            Text(pass.active ? "Season pass active" : radio.races.left == 1 ? "1 free race left" : "\(radio.races.left) free races left").font(.text(17,.bold))
            if pass.active {
                Button("Manage in your Apple Account") {
                    if let url = URL(string:"https://apps.apple.com/account/subscriptions") { openURL(url) }
                }.buttonStyle(LinkButton())
            } else {
                Button("See the season pass",action:offer).buttonStyle(QuietButton(wide:true))
            }
            #if DEBUG
            if pass.testing {
                Button("Test build: start over with 3 free races") {
                    radio.setFreeRaces(FreeRaces())
                    UserDefaults.standard.removeObject(forKey:"pass.offered")
                    Task { await pass.endTestPass() }
                }.buttonStyle(LinkButton())
            }
            #endif
        }
    }

    private func delete() {
        deleting = true
        Task {
            if await account.deleteAccount() { leave(); setUp() }
            deleting = false
        }
    }

    private var help: String {
        if radio.demo { return "Simulated values. Exit the demo to receive the game." }
        if b.connected { return "Receiving live telemetry." }
        if radio.wrongFormat { return "Data is arriving in a format Apex can’t read. Set UDP Format to 2025 or 2026." }
        return "Start driving. The phone and the game must share a network."
    }

    private func title(_ text: String) -> some View {
        HeadlineText(text:text,largest:46).frame(height:84)
    }
}
