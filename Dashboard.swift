import SwiftUI

struct Board {
    var connected = false
    var position = "—", lap = "—", speed = "—", last = "—", best = "—"
    var ahead = "—", behind = "—", battery = "—", drs = "—", wingLabel = "DRS", overtake = "", fuel = "—"
    var front = "—", rear = "—", compound = "Tires", wing = "—"
    var flag = "", penalty = "", plan = "No confirmed pit window"
    init() {}
    var trends = ""
    init(_ input: Race, _ time: Double, trends changes: (ahead: GapChange?, behind: GapChange?)) {
        trends = [changes.ahead?.summary(ahead:true),changes.behind?.summary(ahead:false)]
            .compactMap { $0 }.joined(separator:"  ·  ")
        var r = input
        let session = fresh(&r,1,time) != 0
        let status = fresh(&r,7,time) != 0
        let telemetry = fresh(&r,6,time) != 0
        connected = fresh(&r,2,time) != 0
        if connected {
            if r.pos > 0 && r.pos <= Int32(MAX_CARS) { position = "P\(r.pos)" }
            lap = session && r.total > 0 ? "\(r.lap) / \(r.total)" : "\(r.lap)"
            if r.gap > 0 { ahead = String(format:"%.3f", Double(r.gap)/1000) }
            if r.behind > 0 { behind = String(format:"%.3f", Double(r.behind)/1000) }
            if r.penalty > 0 && r.penalty < 255 { penalty = "+\(r.penalty)s time penalties" }
            last = Self.clock(r.lastMS)
            if r.pit != 0 { flag = "In pit lane" }
        }
        if fresh(&r,11,time) != 0 { best = Self.clock(r.bestMS) }
        if session {
            if r.rain != 0 { flag = "Rain" }
            if r.caution == 1 { flag = r.returning == 1 ? "Safety car coming in" : "Safety car" }
            if r.caution == 2 { flag = r.returning == 1 ? "VSC ending" : "Virtual safety car" }
            if r.caution == 3 { flag = "Formation lap" }
            if r.paused != 0 { flag = "Paused or spectating" }
            if r.red != 0 { flag = "Red flag" }
        }
        if windowOK(&r,time) != 0 {
            plan = "Game pit plan   L\(r.ideal)"
            if (1...Int32(MAX_CARS)).contains(r.rejoin) { plan += "   ·   Est. P\(r.rejoin)" }
        }
        if telemetry { speed = "\(r.speed)" }
        if status {
            let names = [16:"Soft",17:"Medium",18:"Hard",7:"Intermediate",8:"Wet"]
            if let name = names[Int(r.compound)] { compound = "\(name)  ·  \(r.age) laps" }
            battery = session && modernF1(&r) != 0 && r.energy <= 4000000
                ? String(format:"≈%.0f%%",Double(r.energy)/40000)
                : String(format:"%.2f MJ",Double(r.energy)/1e6)
            fuel = String(format:"%+.2f",Double(r.fuel))
            drs = r.allowed != 0 ? "Allowed" : "Off"
        }
        if telemetry && r.drs != 0 { drs = "Open" }
        // 2026 cars replace DRS with active aero and overtake mode.
        if fresh(&r,16,time) != 0 && r.rules26 != 0 {
            wingLabel = "Aero"
            drs = r.aeroStraight != 0 ? "Straight" : r.aeroAllowed != 0 ? "Allowed" : "Corner"
            overtake = r.overtakeActive != 0 ? "Active" : r.overtakeAllowed != 0 ? "Available" :
                r.overtakeIn > 0 ? "In \(r.overtakeIn) m" : "Off"
        }
        if fresh(&r,10,time) != 0 {
            let w = r.tyres, t = r.temp
            front = "\(w.2)%   /   \(w.3)%"
            rear = "\(w.0)%   /   \(w.1)%"
            if telemetry {
                front += "     \(t.2)° / \(t.3)°"
                rear += "     \(t.0)° / \(t.1)°"
            }
            wing = "\(r.leftWing)%   /   \(r.rightWing)%"
        }
    }
    static func clock(_ raw: UInt32) -> String {
        guard raw > 0 && raw != UInt32.max else { return "—" }
        let ms = Int(raw)
        return String(format:"%d:%02d.%03d", ms/60000, (ms/1000)%60, ms%1000)
    }
}

struct Dashboard: View {
    @ObservedObject var radio: Radio
    private var b: Board { radio.board }
    private let lime = Color(red:0.76,green:0.98,blue:0.35)
    private let tile = Color(white:0.105)
    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(11)
            .background(tile,in:RoundedRectangle(cornerRadius:12))
    }
    private var connection: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("CONSOLE OR PC   /   UDP DESTINATION").font(.caption.bold()).foregroundStyle(lime)
            Text("\(radio.ip)   ·   20777").font(.title2.bold().monospacedDigit()).textSelection(.enabled)
            Text("In F1 25, open Telemetry Settings. Turn UDP on and broadcast off. Enter this address and port. Choose format 2025 or 2026 at 20 Hz, then start driving.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("Run strategy demo · 58s") { radio.start(simulated:true,strategy:true) }
                .buttonStyle(.bordered)
            Button("Run 36-second demo") { radio.start(simulated:true) }
                .buttonStyle(.borderedProminent).tint(lime).foregroundColor(.black)
        }.frame(maxWidth:.infinity,alignment:.leading).padding().background(tile,in:RoundedRectangle(cornerRadius:16))
    }
    private var dataPanel: some View {
        VStack(spacing:8) {
            if !b.flag.isEmpty { Text(b.flag).bold().foregroundColor(.orange) }
            if !b.penalty.isEmpty { Text(b.penalty).foregroundColor(.orange) }
            HStack { metric("Position",b.position); metric("Lap",b.lap); metric("km/h",b.speed) }
            HStack { metric("Ahead · s",b.ahead); metric("Behind · s",b.behind) }
            HStack { metric("Last lap",b.last); metric("Best lap",b.best) }
            HStack { metric("ERS",b.battery); metric(b.wingLabel,b.drs); metric("Fuel · laps",b.fuel) }
            if !b.overtake.isEmpty { metric("Overtake mode",b.overtake) }
            Text(b.plan).font(.headline).foregroundStyle(lime).padding(.vertical,4)
            VStack(alignment:.leading,spacing:9) {
                Text(b.compound).bold()
                Text("Left / right   ·   Wear and inner °C").font(.caption).foregroundStyle(.secondary)
                LabeledContent("Front",value:b.front)
                LabeledContent("Rear",value:b.rear)
                LabeledContent("Wing damage",value:b.wing)
                if let estimate = radio.tireForecast {
                    DisclosureGroup(estimate.summary) {
                        Text(estimate.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.font(.subheadline.monospacedDigit()).padding().background(tile,in:RoundedRectangle(cornerRadius:14))
        }
    }
    private var strategyPanel: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("RACE STRATEGY").font(.caption.bold()).foregroundColor(lime)
                Spacer()
                Button("Advise me") { radio.askStrategy(.battle) }
                    .buttonStyle(.bordered).disabled(!b.connected)
            }
            if !b.trends.isEmpty {
                Text("~5s  ·  " + b.trends).font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !radio.strategyStatus.isEmpty {
                Text(radio.strategyStatus).font(.caption).foregroundStyle(.secondary)
            }
            if let advice = radio.advice {
                Text(advice.call).font(.headline)
                Text(advice.reason).font(.subheadline)
                Text(radio.adviceSource).font(.caption).foregroundStyle(.secondary)
            }
            if let pit = radio.pitAssessment {
                DisclosureGroup(pit.summary) {
                    VStack(alignment:.leading,spacing:8) {
                        Text(pit.trafficReason).foregroundStyle(.secondary)
                        Picker("Pit loss",selection:Binding(get:{ radio.pitLoss },set:{ radio.configureLoss($0) })) {
                            Text("Unknown").tag(0)
                            ForEach(5...90,id:\.self) { Text("\($0) seconds").tag($0) }
                        }.pickerStyle(.menu)
                        Text("Say “Pit loss twenty seconds” using your measured loss for this track.")
                        HStack {
                            Button("Undercut") { radio.askStrategy(.undercut) }
                            Button("Overcut") { radio.askStrategy(.overcut) }
                            Button("Rejoin") { radio.askStrategy(.traffic) }
                        }.buttonStyle(.bordered)
                        Text(pit.call).font(.subheadline.bold())
                        Text(pit.reason).foregroundStyle(.secondary)
                    }.padding(.top,6)
                }.font(.subheadline)
            }
            DisclosureGroup("Race goal · " + radio.raceGoal.rawValue) {
                VStack(alignment:.leading,spacing:10) {
                    Picker("Race goal",selection:$radio.raceGoal) {
                        ForEach(RaceGoal.allCases,id:\.self) { goal in Text(goal.rawValue).tag(goal) }
                    }.pickerStyle(.segmented)
                    Toggle("Proactive tactics",isOn:$radio.tacticalCalls)
                    Toggle("On-device AI",isOn:$radio.useAI)
                    Text(Strategist.available
                         ? "AI can compare two viable tactics when you ask. Instant calls use local rules."
                         : "Using local rules. On-device AI needs an available Apple Intelligence model.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Follow up with “What changed?”, “What about now?”, “Previous question” or “What did we decide?”")
                        .font(.caption)
                    Text("Ask “Tire life” or “Can we make it to the end?”")
                        .font(.caption)
                    Text("Try “Am I catching him?” or “Is the car behind closing?”")
                        .font(.caption)
                    Text("Try “Should I push?”, “Why?”, “Protect position” or “Reset strategy”.")
                        .font(.caption)
                }.padding(.top,8)
            }
        }.padding().background(tile,in:RoundedRectangle(cornerRadius:14))
    }

    private var controls: some View {
        VStack(alignment:.leading,spacing:10) {
            Toggle("Hands-free race radio",isOn:$radio.handsFree)
            if radio.handsFree {
                Toggle("Require “Engineer” first",isOn:$radio.noisyRoom)
            }
            Toggle("Important calls only",isOn:$radio.quiet)
            Toggle("Mute voice",isOn:$radio.muted)
            if !radio.prompt.isEmpty { Text(radio.prompt).font(.caption) }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:77))]) {
                ForEach(Question.allCases,id:\.rawValue) { q in
                    Button(q.title) { radio.answer(q.rawValue,urgent:true) }
                        .buttonStyle(.bordered).font(.subheadline)
                }
            }
            if let latest = radio.transcript.first {
                Text(latest).font(.headline).frame(maxWidth:.infinity,alignment:.leading)
                    .padding().background(lime.opacity(0.11),in:RoundedRectangle(cornerRadius:12))
            }
            ForEach(Array(radio.transcript.indices.dropFirst()),id:\.self) { i in
                if radio.transcript.indices.contains(i) {
                    Text(radio.transcript[i]).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Text("APEX  /  RADIO").font(.headline.bold()).tracking(1)
                    Spacer()
                    Text(radio.status).font(.subheadline.bold()).foregroundColor(radio.demo ? .orange : lime)
                }
                if radio.handsFree {
                    Label(radio.authorizing ? "Checking permissions…" :
                          radio.listening ? (radio.noisyRoom ? "Mic active · Say “Engineer” first" : "Mic active · Try “battery”") :
                          !b.connected ? "Mic waiting for race data" : "Mic paused",
                          systemImage: radio.listening ? "mic.fill" : "mic.slash")
                        .font(.subheadline).foregroundColor(radio.listening ? lime : .secondary)
                }
                if radio.demo {
                    if radio.strategyDemo {
                        Text(radio.report.finished ? "Open Demo debrief to review the six laps." :
                             "Six simulated laps. On lap four, ask “Undercut”, reply “20 seconds”, then ask “And the other one?”")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Exit demo and connect game") { radio.start() }.buttonStyle(.bordered)
                } else if !b.connected { connection }
                if b.connected { dataPanel }
                if radio.report.hasData {
                    DisclosureGroup(radio.demo ? "Demo debrief" : "Race debrief · " + radio.report.title) {
                        DebriefView(report:radio.report)
                    }.font(.subheadline.bold()).padding().background(tile,in:RoundedRectangle(cornerRadius:14))
                }
                strategyPanel
                controls
                VoiceSettings(voice: radio.voice) {
                    radio.say("Radio check. Loud and clear.",urgent:true)
                }
                Divider()
                HStack {
                    Button("Test voice") { radio.say("Radio check. Loud and clear.",urgent:true) }.disabled(radio.muted)
                    Button("Restart") { radio.start() }
                    Button(radio.recording ? "Save" : "Record") { radio.toggle() }.disabled(radio.demo)
                }.buttonStyle(.bordered).font(.subheadline)
                if !radio.note.isEmpty { Text(radio.note).font(.caption) }
                Text("Apex \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · \(radio.diagnostics)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if b.connected && !radio.demo { Text("UDP   \(radio.ip)   ·   20777").font(.caption) }
                Text("Enable hands-free before driving. Try “gap behind”, “tires”, “quiet”, “normal radio” or “stop listening”. Mic pauses during replies and switches off in background. No audio saved or uploaded.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(18)
        }.background(Color(white:0.045)).tint(lime)
    }
}
