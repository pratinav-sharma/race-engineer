import SwiftUI

// The lower half of the race screen in time trial. The delta is the number that matters.
struct TrialReadouts: View {
    let trial: TrialBoard
    let log: TrialLog
    var sideways = false

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.top,spacing:12) {
                VStack(alignment:.leading,spacing:0) {
                    Text("Against your best").font(.text(13)).foregroundColor(Palette.muted)
                    Text(delta).font(.display(sideways ? 62 : 84,.black)).foregroundColor(ink)
                        .lineLimit(1).minimumScaleFactor(0.5).frame(height:sideways ? 56 : 74)
                }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
                if !sideways, let lap = log.record?.trace, lap.hasMap {
                    TrackMap(lap:lap,corners:log.corners,marks:trial.focus.map { [$0:""] } ?? [:],car:trial.distance)
                        .frame(width:120,height:96)
                }
            }
            Spacer(minLength:8)
            Rectangle().fill(Palette.line).frame(height:1)
            Spacer(minLength:8)
            LazyVGrid(columns:[GridItem(.flexible(),alignment:.leading),GridItem(.flexible(),alignment:.leading)],
                      alignment:.leading,spacing:sideways ? 4 : 12) {
                time(trial.lastValid ? "Last lap" : "Last lap, invalid",trial.last)
                time("Your best",trial.best,Palette.purple)
                time("Best corners combined",trial.ideal)
                if trial.rival > 0 { time("Rival",trial.rival) }
            }
        }
    }

    private var delta: String {
        guard let ms = trial.delta else { return "—" }
        return Trial.signed(ms,places:2)
    }
    private var ink: Color {
        guard let ms = trial.delta, abs(ms) >= 5 else { return Palette.white }
        return ms < 0 ? Palette.green : Palette.amber
    }
    private func time(_ name: String, _ ms: Int, _ color: Color = Palette.white) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(name).font(.text(13)).foregroundColor(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
            Text(ms > 0 ? LapCoach.short(ms) : "—").font(.display(30,.bold)).foregroundColor(ms > 0 ? color : Palette.muted)
                .lineLimit(1).minimumScaleFactor(0.6).frame(height:34)
        }.accessibilityElement(children:.combine)
    }
}

enum Trial {
    static func signed(_ ms: Int, places: Int = 3) -> String {
        let value = String(format:"%.\(places)f",Double(abs(ms))/1000)
        return (Double(value) == 0 ? "" : ms < 0 ? "−" : "+")+value
    }
}

// Drawn from the car's own position, so it needs no track artwork.
struct TrackMap: View {
    let lap: LapTrace
    let corners: [Corner]
    let marks: [Int:String] // Corners to pick out, with an optional letter.
    var car: Float?

    var body: some View {
        GeometryReader { space in
            let points = place(space.size)
            ZStack {
                line(points,0..<points.count).stroke(Palette.edge,style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
                ForEach(marks.keys.sorted().filter { corners.indices.contains($0) },id:\.self) { i in
                    let c = corners[i], near = lap.range(max(c.start,c.apex-90),min(c.end,c.apex+90))
                    line(points,near).stroke(Palette.amber,style:StrokeStyle(lineWidth:6,lineCap:.round,lineJoin:.round))
                    if let name = marks[i], !name.isEmpty {
                        Text(name).font(.display(17)).foregroundColor(Palette.carbon).frame(width:24,height:24)
                            .background(Circle().fill(Palette.amber))
                            .overlay(Circle().strokeBorder(Palette.panel,lineWidth:2))
                            .position(points[lap.index(c.apex)])
                    }
                }
                if let car, !points.isEmpty {
                    Circle().fill(Palette.white).frame(width:11,height:11).position(points[lap.index(car)])
                }
            }
        }.accessibilityHidden(true)
    }

    private func place(_ size: CGSize) -> [CGPoint] {
        guard let left = lap.x.min(), let right = lap.x.max(), let low = lap.z.min(), let high = lap.z.max() else { return [] }
        let wide = CGFloat(max(right-left,1)), tall = CGFloat(max(high-low,1)), edge: CGFloat = 14
        let scale = min((size.width-2*edge)/wide,(size.height-2*edge)/tall)
        let x = (size.width-wide*scale)/2, y = (size.height-tall*scale)/2
        return zip(lap.x,lap.z).map { CGPoint(x:x+CGFloat($0-left)*scale,y:y+CGFloat($1-low)*scale) }
    }
    private func line(_ points: [CGPoint], _ range: Range<Int>) -> Path {
        Path { p in
            guard !points.isEmpty, !range.isEmpty else { return }
            p.addLines(Array(points[range.clamped(to:0..<points.count)]))
        }
    }
}

// Race and time trial debriefs share the tab when the player has both.
struct DebriefTab<Race: View>: View {
    @ObservedObject var radio: Radio
    @ViewBuilder let race: Race
    @State private var trial = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if let log = radio.trialLog, !log.laps.isEmpty {
                VStack(spacing:0) {
                    if radio.report.hasData {
                        Segments(options:[("Race",false),("Time trial",true)],selection:$trial)
                            .padding(.horizontal,20).padding(.top,8)
                    }
                    if trial || !radio.report.hasData {
                        TrialDebrief(log:log,demo:radio.demo).transition(Motion.page(forward:true,still:still))
                    } else {
                        race.transition(Motion.page(forward:false,still:still))
                    }
                }.clipped()
            } else { race }
        }
        .onAppear { trial = radio.trialIsLatest }
        .onChange(of:radio.trialIsLatest) { trial = $0 }
    }
}

struct TrialDebrief: View {
    let log: TrialLog
    let demo: Bool
    @State private var chosen: Int?
    @State private var open: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    private var lap: TrialLap? { log.laps.first { $0.id == chosen } ?? log.laps.last }

    var body: some View {
        Page {
            ScreenTitle(title:"Time trial",detail:"\(log.laps.count) lap\(log.laps.count == 1 ? "" : "s")")
            picker
            if let lap { detail(lap) }
        }
        .onChange(of:log.laps.last?.id) { _ in chosen = nil; open = nil }
    }

    private var picker: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:8) {
                ForEach(Array(log.laps.enumerated().reversed()),id:\.element.id) { n,item in
                    let on = item.id == lap?.id
                    Button { withAnimation(still ? nil : Motion.slide) { chosen = item.id; open = nil } } label: {
                        VStack(alignment:.leading,spacing:0) {
                            Text(item.id == log.record?.id ? "Lap \(n+1), best" : item.valid ? "Lap \(n+1)" : "Lap \(n+1), invalid")
                                .font(.text(12,.semibold))
                            Text(LapCoach.short(item.milliseconds)).font(.display(22,.bold))
                        }
                        .foregroundColor(on ? Palette.carbon : item.id == log.record?.id ? Palette.purple : item.valid ? Palette.white : Palette.muted)
                        .padding(.horizontal,12).frame(minHeight:52)
                        .background(RoundedRectangle(cornerRadius:6).fill(on ? Palette.white : Palette.raised))
                    }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private func detail(_ lap: TrialLap) -> some View {
        let losses = log.losses(lap.id).sorted { $0.milliseconds > $1.milliseconds }
        let worst = Array(losses.filter { $0.fix != nil && !$0.pass.cut }.prefix(3))
        let letters = ["A","B","C"]
        HStack(alignment:.bottom,spacing:16) {
            Text(LapCoach.short(lap.milliseconds)).font(.display(64,.black)).lineLimit(1).minimumScaleFactor(0.6).frame(height:56)
            Spacer(minLength:0)
            VStack(alignment:.trailing,spacing:0) {
                Text(gap(lap)).font(.display(26)).lineLimit(1)
                if let ideal = log.ideal {
                    Text("Best corners combined \(LapCoach.short(ideal))").font(.text(13)).foregroundColor(Palette.muted)
                        .multilineTextAlignment(.trailing)
                }
            }
        }.accessibilityElement(children:.combine)
        if let first = worst.first, let fix = first.fix {
            Panel {
                SectionLabel("Work on this first")
                Text(fix.cue).font(.display(32)).fixedSize(horizontal:false,vertical:true)
                Text("\(first.corner.place). It cost \(LapCoach.seconds(first.milliseconds)). \(fix.detail)").foregroundColor(Palette.muted)
            }.accessibilityElement(children:.combine)
        } else if !losses.isEmpty {
            Panel {
                Text("Every corner was close to your best").font(.text(17,.bold))
                Text("No corner cost you more than 0.05s.").foregroundColor(Palette.muted)
            }
        }
        if let best = log.record?.trace, best.hasMap {
            TrackMap(lap:best,corners:log.corners,
                     marks:Dictionary(uniqueKeysWithValues:zip(worst.map(\.index),letters))).frame(height:210)
        }
        if losses.isEmpty {
            Text("Set one valid lap to compare corners.").foregroundColor(Palette.muted)
        } else {
            VStack(alignment:.leading,spacing:0) {
                SectionLabel("Time lost by corner").padding(.bottom,8)
                ForEach(losses) { loss in
                    row(loss,letter:worst.firstIndex(of:loss).map { letters[$0] },lap:lap,most:max(losses[0].milliseconds,1))
                }
            }
        }
        Text((demo ? "From the demo, on an invented circuit. " : "")+"Each corner is compared with your own best pass through it. Lockup, wheelspin and slide calls are estimates.")
            .font(.text(13)).foregroundColor(Palette.muted)
    }

    private func gap(_ lap: TrialLap) -> String {
        guard lap.valid else { return "Invalid" }
        guard let best = log.record, best.id != lap.id else { return "Your best" }
        return Trial.signed(lap.milliseconds-best.milliseconds)
    }

    private func row(_ loss: TrialLog.Loss, letter: String?, lap: TrialLap, most: Int) -> some View {
        let shown = open == loss.index
        return VStack(alignment:.leading,spacing:0) {
            Rectangle().fill(Palette.line).frame(height:1)
            Button { withAnimation(still ? nil : Motion.slide) { open = shown ? nil : loss.index } } label: {
                HStack(spacing:12) {
                    Text(letter ?? "").font(.display(17)).foregroundColor(Palette.carbon).frame(width:24,height:24)
                        .background(Circle().fill(letter == nil ? Color.clear : Palette.amber)).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:4) {
                        Text(loss.corner.place).font(.text(16,.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        GeometryReader { space in
                            RoundedRectangle(cornerRadius:2).fill(letter == nil ? Palette.edge : Palette.amber)
                                .frame(width:max(2,space.size.width*CGFloat(max(loss.milliseconds,0))/CGFloat(most)))
                        }.frame(height:5)
                    }
                    Text(loss.pass.cut ? "Cut" : loss.milliseconds <= 0 ? "Best" : Trial.signed(loss.milliseconds,places:2))
                        .font(.display(24,.bold)).frame(width:62,alignment:.trailing)
                    Image(systemName:"chevron.down").font(.system(size:13,weight:.bold)).foregroundColor(Palette.muted)
                        .rotationEffect(.degrees(shown ? 180 : 0)).accessibilityHidden(true)
                }.frame(minHeight:56).contentShape(Rectangle())
            }.buttonStyle(PressStyle()).accessibilityHint(shown ? "Hides the detail" : "Shows the detail")
            if shown { CornerDetail(loss:loss,lap:lap,best:log.record).padding(.bottom,14).transition(.opacity) }
        }
    }
}

struct CornerDetail: View {
    let loss: TrialLog.Loss
    let lap: TrialLap
    let best: TrialLap?

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let fix = loss.fix {
                Text("\(fix.cue). \(fix.detail)").fixedSize(horizontal:false,vertical:true)
            }
            Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:6) {
                GridRow {
                    Text("")
                    Text("This lap").gridColumnAlignment(.trailing)
                    Text("Your best").gridColumnAlignment(.trailing)
                }.font(.text(13)).foregroundColor(Palette.muted)
                line("Into the apex, s",clock(loss.pass.entry),clock(loss.best.entry))
                line("Out of the corner, s",clock(loss.pass.exit),clock(loss.best.exit))
                line("Braking starts, m before apex",before(loss.pass.brake),before(loss.best.brake))
                line("Slowest, km/h",speed(loss.pass.slowest),speed(loss.best.slowest))
                line("Full throttle, m after apex",after(loss.pass.power),after(loss.best.power))
            }
            if !slips.isEmpty { Text(slips).font(.text(14,.semibold)).foregroundColor(Palette.amber) }
            if let best, best.id != lap.id {
                SpeedChart(lap:lap.trace,best:best.trace,from:loss.corner.start,
                           to:min(loss.corner.end,loss.corner.apex+250),apex:loss.corner.apex)
            }
        }
    }

    private func line(_ name: String, _ mine: String, _ other: String) -> some View {
        GridRow {
            Text(name).font(.text(14)).frame(maxWidth:.infinity,alignment:.leading)
            Text(mine).font(.display(20,.bold))
            Text(other).font(.display(20,.bold)).foregroundColor(Palette.purple)
        }
    }
    private func clock(_ ms: Int) -> String { String(format:"%.2f",Double(ms)/1000) }
    private func speed(_ v: Float) -> String { "\(Int(v.rounded()))" }
    private func before(_ d: Float?) -> String { d.map { "\(Int((loss.corner.apex-$0).rounded()))" } ?? "—" }
    private func after(_ d: Float?) -> String { d.map { "\(max(0,Int(($0-loss.corner.apex).rounded())))" } ?? "—" }

    private var slips: String {
        let p = loss.pass
        let seen = [("Front lockup",p.frontLock),("Rear lockup",p.rearLock),("Wheelspin",p.spin),("Understeer",p.understeer),
                    ("Oversteer",p.entryOversteer+p.exitOversteer)].filter { $0.1 >= CoachLimits.slipTime }
        return seen.map { String(format:"%@ %.1fs",$0.0,$0.1) }.joined(separator:", ")
    }
}

// Speed through one corner. The best lap wears purple, as it does everywhere else.
struct SpeedChart: View {
    let lap: LapTrace, best: LapTrace
    let from: Float, to: Float, apex: Float

    var body: some View {
        let mine = lap.range(from,to).map { lap.speed[$0] }, other = best.range(from,to).map { best.speed[$0] }
        let low = ((mine+other).min() ?? 0)-10, high = max((mine+other).max() ?? 1,low+20)+10
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:14) {
                Text("Speed, km/h").foregroundColor(Palette.muted)
                Spacer()
                key("This lap",Palette.white)
                key("Best lap",Palette.purple)
            }.font(.text(13))
            HStack(spacing:8) {
                VStack(alignment:.trailing) {
                    Text("\(Int(high))")
                    Spacer()
                    Text("\(Int(low))")
                }.font(.display(14,.bold)).foregroundColor(Palette.muted)
                GeometryReader { space in
                    let x = space.size.width*CGFloat((apex-from)/max(to-from,1))
                    Path { p in p.move(to:CGPoint(x:x,y:0)); p.addLine(to:CGPoint(x:x,y:space.size.height)) }
                        .stroke(Palette.line,lineWidth:1)
                    Text("Apex").font(.text(12)).foregroundColor(Palette.muted).position(x:x+20,y:8)
                    curve(best,space.size,low,high).stroke(Palette.purple,style:StrokeStyle(lineWidth:2,lineJoin:.round))
                    curve(lap,space.size,low,high).stroke(Palette.white,style:StrokeStyle(lineWidth:2,lineJoin:.round))
                }
            }.frame(height:120)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Speed through the corner. Slowest \(Int(mine.min() ?? 0)) this lap, \(Int(other.min() ?? 0)) on your best lap.")
    }

    private func key(_ name: String, _ color: Color) -> some View {
        HStack(spacing:6) { Rectangle().fill(color).frame(width:14,height:2); Text(name) }
    }
    private func curve(_ trace: LapTrace, _ size: CGSize, _ low: Float, _ high: Float) -> Path {
        Path { p in
            p.addLines(trace.range(from,to).map {
                CGPoint(x:size.width*CGFloat((trace.distance[$0]-from)/max(to-from,1)),
                        y:size.height*CGFloat((high-trace.speed[$0])/(high-low)))
            })
        }
    }
}
