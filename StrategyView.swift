import SwiftUI

struct StrategyView: View {
    @ObservedObject var radio: Radio
    @State private var overcut = false
    private var b: Board { radio.board }

    var body: some View {
        Page {
            ScreenTitle(title:"Strategy",detail:b.connected ? "\(b.position), lap \(b.lap)" : "")
            if !b.connected {
                Panel {
                    Text("Strategy needs live race data").font(.text(17,.bold))
                    Text("Connect the game or run a demo to see pit, tire and rejoin estimates.").foregroundColor(Palette.muted)
                }
            } else {
                stopPanel
                if !b.forecast.isEmpty { WeatherPanel(board:b,call:radio.rainCall) { radio.askStrategy(.rain) } }
                if radio.rainCall?.overridesStop != true, let plan = radio.racePlan {
                    RacePlanPanel(plan:plan,lap:b.lapNumber) { radio.askStrategy(.racePlan) }
                }
                if let pit = radio.pitAssessment {
                    rejoinPanel(pit)
                    if radio.rainCall?.overridesStop != true { comparisonPanel(pit) }
                }
                if let plan = radio.safetyCarPlan {
                    Panel {
                        HStack(alignment:.top,spacing:10) {
                            Image(systemName:"flag.fill").foregroundColor(Palette.yellow).accessibilityHidden(true)
                            VStack(alignment:.leading,spacing:4) {
                                Text(plan.call).font(.text(16,.bold))
                                Text(plan.reason).font(.text(14)).foregroundColor(Palette.muted)
                            }
                            Spacer(minLength:0)
                            listen("Hear the safety car plan") { radio.askStrategy(.safetyCar) }
                        }
                    }
                }
            }
            VStack(alignment:.leading,spacing:6) {
                SectionLabel("Race goal")
                Segments(options:RaceGoal.allCases.map { ($0.rawValue,$0) },selection:$radio.raceGoal)
            }
            Button("Advise me") { radio.askStrategy(.battle) }.buttonStyle(PrimaryButton()).disabled(!b.connected)
            if let advice = radio.advice {
                Panel {
                    Text(advice.call).font(.text(17,.bold))
                    Text(advice.reason).foregroundColor(Palette.muted)
                    Text(radio.adviceSource).font(.text(13)).foregroundColor(Palette.muted)
                }
            } else if !radio.strategyStatus.isEmpty {
                Text(radio.strategyStatus).font(.text(14)).foregroundColor(Palette.muted)
            }
            Panel {
                Toggle("Proactive tactics",isOn:$radio.tacticalCalls)
                Toggle("On-device AI",isOn:$radio.useAI)
                Text(Strategist.available
                     ? "AI can compare two viable tactics when you ask. Instant calls use local rules."
                     : "Using local rules. On-device AI needs an available Apple Intelligence model.")
                    .font(.text(13)).foregroundColor(Palette.muted)
            }.tint(Palette.green)
        }
    }

    private func listen(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:"speaker.wave.2.fill").frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(PressStyle()).accessibilityLabel(label)
    }

    private var stopPanel: some View {
        Panel {
            Text(stopTitle).font(.display(32)).lineLimit(2).minimumScaleFactor(0.7)
            if b.total > 1 {
                StintTimeline(board:b,lapsLeft:radio.tireForecast?.lapsLeft)
            }
            if let forecast = radio.tireForecast {
                Text(forecast.reason).font(.text(14)).foregroundColor(Palette.muted)
            }
        }
    }

    private var stopTitle: String {
        if let rain = radio.rainCall, rain.overridesStop { return rain.advice.call }
        if let pit = radio.pitAssessment { return pit.call }
        guard b.stopLap > 0 else { return "No confirmed pit window" }
        return "Planned stop lap \(b.stopLap)."
    }

    private func rejoinPanel(_ pit: PitAssessment) -> some View {
        Panel {
            HStack {
                Text(pit.summary).font(.text(17,.bold)).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:8)
                listen("Hear the rejoin estimate") { radio.askStrategy(.traffic) }
            }
            Text(pit.trafficReason).font(.text(14)).foregroundColor(Palette.muted)
            HStack {
                Text("Pit loss").font(.text(15,.semibold))
                Spacer()
                Picker("Pit loss",selection:Binding(get:{ radio.pitLoss },set:{ radio.configureLoss($0) })) {
                    Text("Unknown").tag(0)
                    ForEach(5...90,id:\.self) { Text("\($0) seconds").tag($0) }
                }.pickerStyle(.menu).tint(Palette.white)
            }.frame(minHeight:44)
        }
    }

    private func comparisonPanel(_ pit: PitAssessment) -> some View {
        Panel {
            Segments(options:[("Undercut",false),("Overcut",true)],selection:$overcut,base:Palette.carbon)
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:4) {
                    Text(overcut ? pit.overcutCall : pit.undercutCall).font(.text(16,.bold))
                    Text(overcut ? pit.overcutReason : pit.undercutReason).font(.text(14)).foregroundColor(Palette.muted)
                }
                Spacer(minLength:8)
                listen(overcut ? "Hear the overcut call" : "Hear the undercut call") {
                    radio.askStrategy(overcut ? .overcut : .undercut)
                }
            }
        }
    }
}

// The current set, the pit window and the 65% wear point on one race-length bar.
struct StintTimeline: View {
    let board: Board
    let lapsLeft: Int?
    private func x(_ lap: Int, _ width: CGFloat) -> CGFloat {
        let last = max(board.total,1)
        return width*CGFloat(min(max(lap,0),last))/CGFloat(last)
    }
    private var start: Int { max(board.lapNumber-board.tireAge-1,0) }
    private var wearLap: Int? {
        guard let lapsLeft, lapsLeft <= 10, board.lapNumber+lapsLeft < board.total else { return nil }
        return board.lapNumber+lapsLeft
    }

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            GeometryReader { space in
                let width = space.size.width
                let done = board.lapNumber-1
                ZStack(alignment:.leading) {
                    Rectangle().fill(Palette.raised).frame(height:14)
                    Rectangle().fill(Palette.tire(board.tireName))
                        .frame(width:max(x(done,width)-x(start,width),2),height:14).offset(x:x(start,width))
                    if board.stopLap > 0 {
                        Rectangle().strokeBorder(Palette.white,lineWidth:2)
                            .frame(width:max(x(board.lastStopLap,width)-x(board.stopLap-1,width),8),height:24)
                            .offset(x:x(board.stopLap-1,width))
                    }
                    if let wearLap {
                        Rectangle().fill(Palette.amber).frame(width:3,height:24).offset(x:x(wearLap,width)-1)
                    }
                    Rectangle().fill(Palette.white).frame(width:3,height:30).offset(x:x(done,width)-1)
                }.frame(maxHeight:.infinity)
            }.frame(height:30)
            HStack {
                Text("L1")
                Spacer()
                Text("Now L\(board.lapNumber)").foregroundColor(Palette.white)
                Spacer()
                Text("L\(board.total)")
            }.font(.display(15,.bold)).foregroundColor(Palette.muted)
            HStack(spacing:16) {
                if board.stopLap > 0 {
                    Label(board.lastStopLap > board.stopLap ? "Window L\(board.stopLap) to L\(board.lastStopLap)" : "Stop L\(board.stopLap)",
                          systemImage:"rectangle").foregroundColor(Palette.white)
                }
                if let wearLap {
                    Label("65% wear about L\(wearLap)",systemImage:"exclamationmark.triangle").foregroundColor(Palette.amber)
                }
            }.font(.text(13,.semibold))
        }.accessibilityElement(children:.combine)
    }
}
