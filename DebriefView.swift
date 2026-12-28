import SwiftUI

struct DebriefView: View {
    let report: Debrief
    let demo: Bool
    var synced = false
    var free: Int?
    var prices: PassPrices?
    var offer: () -> Void = {}

    private func gain(_ value: Int) -> String {
        if value == 0 { return "Held" }
        return value > 0 ? "+\(value)" : "−\(-value)"
    }

    private func comparison(_ lap: Debrief.Lap) -> String {
        guard let ms = report.delta(for:lap), let best = report.best(for:lap) else { return "" }
        let benchmark = ms == 0 ? "Group best" : String(format:"+%.3fs vs L%d",Double(ms)/1000,best.number)
        guard let prior = report.previousDelta(for:lap) else { return benchmark }
        return benchmark + String(format:", %+.3fs vs previous",Double(prior)/1000)
    }

    var body: some View {
        Page {
            ScreenTitle(title:"Debrief")
            if let first = report.laps.first, let last = report.laps.last {
                HStack(alignment:.bottom,spacing:16) {
                    Text("P\(last.end)").font(.display(104,.black)).fixedSize().frame(height:84)
                    VStack(alignment:.leading,spacing:0) {
                        Text(report.title).font(.display(26)).lineLimit(1).minimumScaleFactor(0.6)
                        Text("Observed P\(first.start) → P\(last.end), \(report.laps.count) laps")
                            .font(.text(14)).foregroundColor(Palette.muted)
                    }
                }.accessibilityElement(children:.combine)
                Text(demo ? "From the demo. Your last race is still saved." : synced ? "Saves to your account after the race." : "Saved on this iPhone.")
                    .font(.text(13)).foregroundColor(Palette.muted)
                if let free, free < FreeRaces.limit { FreeRacePanel(left:free,prices:prices,offer:offer) }
                if report.laps.count > 1 {
                    Panel {
                        SectionLabel("Position by lap")
                        PositionChart(laps:report.laps)
                    }
                }
                ForEach(report.highlights,id:\.self) { Text($0).font(.text(15,.semibold)) }
                ForEach(report.laps.reversed()) { row($0) }
                Text("Time gaps use the best clean lap on the same tire compound in matching wet or dry conditions. Missing laps are omitted.")
                    .font(.text(13)).foregroundColor(Palette.muted)
            } else {
                Panel {
                    Text(report.finished ? report.title : "No laps recorded yet").font(.text(17,.bold))
                    Text("Finish a full lap in a race and your positions, lap times and pit stops appear here.")
                        .foregroundColor(Palette.muted)
                }
            }
        }
    }

    private func row(_ lap: Debrief.Lap) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Rectangle().fill(Palette.line).frame(height:1)
            HStack(spacing:14) {
                Text("L\(lap.number)")
                Text("P\(lap.start) → P\(lap.end)")
                Text(gain(lap.gain)).foregroundColor(lap.gain > 0 ? Palette.green : lap.gain < 0 ? Palette.white : Palette.muted)
                Spacer()
                Text(lap.milliseconds.map { Board.clock(UInt32(clamping:$0)) } ?? "—")
                    .foregroundColor(report.delta(for:lap) == 0 ? Palette.purple : Palette.white)
            }.font(.display(20,.bold))
            let details = [comparison(lap),lap.notes].filter { !$0.isEmpty }
            if !details.isEmpty { Text(details.joined(separator:". ")).font(.text(13)).foregroundColor(Palette.muted) }
        }.accessibilityElement(children:.combine)
    }
}

struct PositionChart: View {
    let laps: [Debrief.Lap]
    private var top: Int { laps.map { min($0.start,$0.end) }.min() ?? 1 }
    private var bottom: Int { max(laps.map { max($0.start,$0.end) }.max() ?? 2,top+1) }

    var body: some View {
        VStack(spacing:6) {
            HStack(spacing:8) {
                VStack(alignment:.leading) {
                    Text("P\(top)")
                    Spacer()
                    Text("P\(bottom)")
                }
                GeometryReader { space in
                    ZStack(alignment:.topLeading) {
                        ForEach(laps) { lap in
                            if lap.caution {
                                Rectangle().fill(Palette.yellow.opacity(0.3))
                                    .frame(width:space.size.width/CGFloat(span)).offset(x:x(lap.number,space.size))
                            }
                        }
                        ForEach(top...bottom,id:\.self) { place in
                            Rectangle().fill(Palette.line).frame(height:1).offset(y:y(place,space.size))
                        }
                        line(space.size).stroke(Palette.white,style:StrokeStyle(lineWidth:3,lineJoin:.round))
                        ForEach(laps.filter { $0.pit }) { lap in
                            Circle().fill(Palette.panel).overlay(Circle().strokeBorder(Palette.white,lineWidth:3))
                                .frame(width:12,height:12)
                                .offset(x:x(lap.number+1,space.size)-6,y:y(lap.end,space.size)-6)
                        }
                    }
                }
            }.frame(height:110)
            HStack(spacing:14) {
                Text("L\(first)")
                Spacer()
                if laps.contains(where: { $0.pit }) { Label("Pit lane",systemImage:"circle").foregroundColor(Palette.white) }
                if laps.contains(where: { $0.caution }) { Label("Caution",systemImage:"flag").foregroundColor(Palette.yellow) }
                Spacer()
                Text("L\(first+span-1)")
            }
        }
        .font(.display(14,.bold)).foregroundColor(Palette.muted)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Position by lap, from P\(laps.first?.start ?? 0) to P\(laps.last?.end ?? 0)")
    }

    private var first: Int { laps.first?.number ?? 1 }
    private var span: Int { max((laps.last?.number ?? 1)-first+1,1) }
    private func x(_ lap: Int, _ size: CGSize) -> CGFloat { size.width*CGFloat(lap-first)/CGFloat(span) }
    private func y(_ place: Int, _ size: CGSize) -> CGFloat { size.height*CGFloat(place-top)/CGFloat(bottom-top) }

    // Laps missing from the recording leave a gap in the line.
    private func line(_ size: CGSize) -> Path {
        var p = Path()
        var previous: Int?
        for lap in laps {
            let begin = CGPoint(x:x(lap.number,size),y:y(lap.start,size))
            if previous == lap.number-1 { p.addLine(to:begin) } else { p.move(to:begin) }
            p.addLine(to:CGPoint(x:x(lap.number+1,size),y:y(lap.start,size)))
            p.addLine(to:CGPoint(x:x(lap.number+1,size),y:y(lap.end,size)))
            previous = lap.number
        }
        return p
    }
}
