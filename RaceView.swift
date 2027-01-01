import SwiftUI

// Read in half a second from beside the TV: the call, then position and gaps.
struct RaceView: View {
    @ObservedObject var radio: Radio
    let open: (Dashboard.Tab) -> Void
    let connect: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    private var b: Board { radio.board }

    var body: some View {
        GeometryReader { space in
            if space.size.width > space.size.height {
                HStack(spacing:0) {
                    callArea.padding(.leading,20).padding(.trailing,60).padding(.vertical,16)
                        .frame(width:space.size.width*0.63)
                        .background(FieldBackground(kind:radio.call.kind,sideways:true).ignoresSafeArea())
                    VStack(alignment:.leading,spacing:0) {
                        if let trial = radio.trial { TrialReadouts(trial:trial,log:radio.trialTrack,sideways:true) } else {
                        place
                        Spacer(minLength:4)
                        HStack(spacing:16) { gaps }
                        Spacer(minLength:4)
                        prepared(short:true)
                        tireHeader
                        Spacer(minLength:4)
                        readouts(short:true)
                        }
                    }.padding(.vertical,16).padding(.trailing,16).frame(maxWidth:.infinity,alignment:.leading)
                }
            } else {
                VStack(spacing:0) {
                    callArea.padding(.horizontal,20).padding(.top,6).padding(.bottom,46)
                        .frame(height:space.size.height*0.47)
                        .background(FieldBackground(kind:radio.call.kind).ignoresSafeArea(edges:.top))
                    // Small phones keep the call, position, gaps and tire life.
                    Group {
                        if let trial = radio.trial {
                            TrialReadouts(trial:trial,log:radio.trialTrack)
                        } else {
                            ViewThatFits(in:.vertical) {
                                details(wheels:true,footer:true)
                                details(wheels:true,footer:false)
                                details(wheels:false,footer:false)
                            }
                        }
                    }.padding(.horizontal,20).padding(.vertical,8).frame(maxHeight:.infinity)
                }
            }
        }
        .overlay { AlongsideBars(side:radio.alongside) }
        .foregroundColor(Palette.white)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var callArea: some View {
        let call = radio.call
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Image(systemName:call.kind.symbol).font(.system(size:20,weight:.bold)).accessibilityHidden(true)
                Text(call.tag.uppercased()).font(.display(24)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:4)
                pill(micName,symbol:radio.listening ? "mic.fill" : "mic.slash") { open(.radio) }
                    .accessibilityLabel("Microphone \(micName). Open radio.")
                pill(linkName,symbol:b.connected ? "circle.fill" : "circle",small:true,action:connect)
                    .accessibilityLabel("\(linkName). Open connection.")
            }.frame(height:44)
            VStack(alignment:.leading,spacing:8) {
                HeadlineText(text:call.headline)
                Text(call.reason).font(.text(17,.semibold)).lineLimit(3).minimumScaleFactor(0.8)
                    .fixedSize(horizontal:false,vertical:true)
            }.id(call.headline).transition(Motion.call(still:still))
        }
        .foregroundColor(call.kind.ink)
        .animation(Motion.quick,value:call.headline)
    }

    private var micName: String {
        if radio.listening { return "On" }
        if radio.handsFree || radio.talking { return "Wait" }
        return radio.talkButton == nil ? "Off" : "Ready"
    }
    private var linkName: String { radio.demo ? "Demo" : b.connected ? "Live" : "Offline" }

    private func pill(_ name: String, symbol: String, small: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:7) {
                Image(systemName:symbol).font(.system(size:small ? 9 : 14,weight:.bold))
                Text(name).font(.text(14,.bold))
            }.padding(.horizontal,13).frame(height:44)
                .overlay(Capsule().strokeBorder(radio.call.kind.ink,lineWidth:2))
                .contentShape(Capsule())
        }.buttonStyle(PressStyle())
    }

    private func details(wheels: Bool, footer: Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.top,spacing:12) {
                place.frame(width:118,alignment:.leading)
                gaps
            }
            Spacer(minLength:10)
            prepared(short:false)
            Button { open(.strategy) } label: { tires(wheels:wheels) }.buttonStyle(PressStyle())
                .accessibilityHint("Opens strategy")
            if footer {
                Spacer(minLength:10)
                readouts(short:false)
            }
        }
    }

    private var place: some View {
        VStack(alignment:.leading,spacing:0) {
            Text(b.position).font(.display(76,.black)).fixedSize().frame(height:62)
            Text("Lap \(b.lap)").font(.display(18,.bold)).foregroundColor(Palette.muted).lineLimit(1)
        }.accessibilityElement(children:.combine)
    }

    @ViewBuilder private var gaps: some View {
        gap("Ahead, s",b.ahead,b.aheadTrend,ahead:true)
        gap("Behind, s",b.behind,b.behindTrend,ahead:false)
    }

    private func gap(_ name: String, _ value: String, _ trend: GapChange?, ahead: Bool) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(name).font(.text(13)).foregroundColor(Palette.muted)
            Text(value).font(.display(38)).lineLimit(1).minimumScaleFactor(0.6).frame(height:40)
            Text(trendName(trend)).font(.text(13,.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundColor(trend?.helps(ahead:ahead) == true ? Palette.green : trend == nil ? Palette.muted : Palette.white)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }

    private func trendName(_ trend: GapChange?) -> String {
        guard let trend else { return !b.connected ? " " : b.caution != 0 || b.red ? "Trend paused" : "No trend yet" }
        return trend.short
    }

    // The decision is ready before a safety car appears.
    @ViewBuilder private func prepared(short: Bool) -> some View {
        if radio.tacticalCalls, let rain = radio.rainCall, rain.advice.move != .box, RaceCall(rain.advice).headline != radio.call.headline {
            RainRow(call:rain,short:short)
        } else if let plan = radio.safetyCarPlan {
            HStack(alignment:.top,spacing:8) {
                Image(systemName:"flag").font(.system(size:14,weight:.bold)).foregroundColor(Palette.yellow)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:0) {
                    Text(plan.call).font(.text(short ? 13 : 15,.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    if !short {
                        Text(plan.reason).font(.text(13)).foregroundColor(Palette.muted).lineLimit(1).truncationMode(.tail)
                    }
                }
            }.padding(.bottom,short ? 6 : 10).accessibilityElement(children:.combine)
        }
    }

    private var tireHeader: some View {
        HStack(spacing:10) {
            TireBadge(name:b.tireName)
            VStack(alignment:.leading,spacing:0) {
                Text(b.tireName.isEmpty ? "Tires" : "\(b.tireName), \(b.tireAge) lap\(b.tireAge == 1 ? "" : "s")")
                    .font(.text(16,.bold)).lineLimit(1)
                Text(tireLife).font(.text(13)).foregroundColor(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
        }.accessibilityElement(children:.combine)
    }

    private var tireLife: String {
        if let forecast = radio.tireForecast { return forecast.summary }
        guard b.connected else { return "Waiting for the game" }
        return b.rain ? "Wear forecast paused in the wet" : b.caution != 0 || b.red ? "Tire life paused" : "Tire life needs more green laps"
    }

    private func tires(wheels: Bool) -> some View {
        Panel {
            tireHeader
            if wheels {
                let names = ["Front left","Front right","Rear left","Rear right"]
                let worst = b.wear?.max()
                VStack(spacing:8) {
                    ForEach([0,2],id:\.self) { row in
                        HStack(spacing:18) {
                            ForEach([row,row+1],id:\.self) { i in
                                WearBar(name:names[i],wear:b.wear?[i],worst:b.wear?[i] == worst)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func readouts(short: Bool) -> some View {
        HStack(alignment:.top,spacing:10) {
            readout("ERS",b.battery.replacingOccurrences(of:"≈",with:""))
            readout(b.wingLabel,b.drs)
            if !b.overtake.isEmpty { readout("Overtake",b.overtake) }
            readout("Fuel, laps",b.fuel,color:b.fuelLow ? Palette.amber : Palette.white)
            if !short && b.overtake.isEmpty { readout("Last lap",b.last) }
        }
    }

    private func readout(_ name: String, _ value: String, color: Color = Palette.white) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(name).font(.text(12)).foregroundColor(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.display(23,.bold)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.6).frame(height:28)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}

// A full-height bar on the side that has a car, clear from the corner of the eye.
struct AlongsideBars: View {
    let side: Spotter.Side
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing:0) {
            if side == .left || side == .both { bar("chevron.left",.leading) }
            Spacer(minLength:0)
            if side == .right || side == .both { bar("chevron.right",.trailing) }
        }
        .animation(Motion.quick,value:side)
        .allowsHitTesting(false)
    }

    private func bar(_ symbol: String, _ edge: Edge) -> some View {
        VStack(spacing:14) {
            ForEach(0..<3,id:\.self) { _ in Image(systemName:symbol).font(.system(size:12,weight:.black)) }
        }
        .foregroundColor(Palette.carbon)
        .frame(width:14).frame(maxHeight:.infinity)
        .background(Palette.amber.ignoresSafeArea())
        .transition(still ? .opacity : .move(edge:edge).combined(with:.opacity))
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(edge == .leading ? "Car on your left" : "Car on your right")
    }
}

// Wear against the 65% planning point.
struct WearBar: View {
    let name: String
    let wear: Int?
    let worst: Bool
    private var color: Color { (wear ?? 0) >= 65 ? Palette.amber : worst ? Palette.white : Palette.muted }
    var body: some View {
        VStack(spacing:3) {
            HStack(alignment:.firstTextBaseline) {
                Text(name).font(.text(13)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:4)
                Text(wear.map { "\($0)%" } ?? "—").font(.display(21)).frame(height:22)
            }.foregroundColor(color)
            GeometryReader { space in
                ZStack(alignment:.leading) {
                    Rectangle().fill(Palette.line)
                    Rectangle().fill(color).frame(width:space.size.width*CGFloat(min(wear ?? 0,100))/100)
                    Rectangle().fill(Palette.amber).frame(width:2,height:12).offset(x:space.size.width*0.65)
                }
            }.frame(height:6)
        }.accessibilityElement(children:.ignore)
            .accessibilityLabel(wear.map { "\(name) \($0) percent worn" } ?? "\(name), no reading")
    }
}
