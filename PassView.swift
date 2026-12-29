import SwiftUI

// One ticket sells the year. The month is a small link below it.
struct OfferView: View {
    @ObservedObject var pass: PassStore
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("APEX RADIO").font(.display(24,.black)).accessibilityLabel("Apex Radio")
                Spacer()
                Button("Not now",action:close).buttonStyle(LinkButton(line:false))
            }.frame(height:44).padding(.horizontal,20)
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    HeadlineText(text:"Your seat for the whole year",largest:52).frame(height:94)
                    if let prices = pass.prices {
                        ticket(prices)
                    } else {
                        Panel {
                            Text("Can’t load the season pass").font(.text(17,.bold))
                            Text("Check your internet connection, then try again.").foregroundColor(Palette.muted)
                            Button("Try again") { Task { await pass.load() } }.buttonStyle(QuietButton(wide:true))
                        }
                    }
                    if !pass.problem.isEmpty {
                        Label(pass.problem,systemImage:"exclamationmark.triangle").font(.text(14,.semibold)).foregroundColor(Palette.amber)
                    }
                }.padding(.horizontal,20).padding(.vertical,12)
            }
            footer
        }
        .font(.text(15)).foregroundColor(Palette.white)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task { await pass.load() }
    }

    private func ticket(_ prices: PassPrices) -> some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                HStack {
                    Text("SEASON PASS").font(.display(25,.black))
                    Spacer()
                    if let saving = prices.saving {
                        Text("SAVE \(saving)%").font(.display(19)).foregroundColor(Palette.green)
                            .padding(.horizontal,9).padding(.vertical,3)
                            .background(RoundedRectangle(cornerRadius:4).fill(Palette.carbon))
                    }
                }
                HeadlineText(text:prices.yearly,largest:114).frame(height:102)
                    .padding(.top,14)
                Text("for 12 months").font(.text(18,.bold))
            }.padding(.horizontal,22).padding(.top,18).padding(.bottom,16)
            HStack {
                Text("Every race. Every call. Every voice.").font(.text(15,.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:8)
                Barcode().fill(Palette.carbon).frame(width:44,height:30).accessibilityHidden(true)
            }.padding(.horizontal,22).frame(height:Ticket.stub)
        }
        .foregroundColor(Palette.carbon)
        .background(Ticket().fill(Palette.white,style:FillStyle(eoFill:true)))
        .overlay(alignment:.bottom) {
            Perforation().stroke(Palette.edge,style:StrokeStyle(lineWidth:2,dash:[7,6]))
                .frame(height:2).padding(.horizontal,20).offset(y:-Ticket.stub).accessibilityHidden(true)
        }
        .accessibilityElement(children:.combine).accessibilityRemoveTraits(.isHeader)
    }

    // Restoring has to work even when the prices can’t load.
    private var footer: some View {
        VStack(spacing:4) {
            if let prices = pass.prices {
                Button(pass.busy ? "One moment" : "Get the year for \(prices.yearly)") { Task { await pass.buy(.yearly) } }
                    .buttonStyle(PrimaryButton())
                Button("or \(prices.monthly) a month") { Task { await pass.buy(.monthly) } }.buttonStyle(LinkButton())
            }
            Text(pass.testing ? "Test build: nothing is charged." : "Renews until you cancel in your Apple Account.")
                .font(.text(13)).foregroundColor(Palette.muted)
            HStack(spacing:14) {
                Button("Restore purchases") { Task { await pass.restore() } }
                link("Terms","ApexTermsURL")
                link("Privacy","ApexPrivacyURL")
            }.buttonStyle(LinkButton(line:false))
        }.disabled(pass.busy).padding(.horizontal,20).padding(.bottom,4)
    }

    // A page that has no address yet has no button.
    @ViewBuilder private func link(_ name: String, _ key: String) -> some View {
        if let address = Bundle.main.object(forInfoDictionaryKey:key) as? String, let url = URL(string:address), url.scheme == "https" {
            Button(name) { openURL(url) }
        }
    }
}

struct Ticket: Shape {
    static let stub: CGFloat = 70
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect:r,cornerRadius:10)
        for x in [r.minX,r.maxX] {
            // Only the half inside the ticket is cut out.
            p.addArc(center:CGPoint(x:x,y:r.maxY-Self.stub),radius:12,startAngle:.degrees(-90),endAngle:.degrees(90),
                     clockwise:x == r.maxX)
            p.closeSubpath()
        }
        return p
    }
}

struct Perforation: Shape {
    func path(in r: CGRect) -> Path {
        Path { $0.move(to:CGPoint(x:r.minX,y:r.midY)); $0.addLine(to:CGPoint(x:r.maxX,y:r.midY)) }
    }
}

struct Barcode: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (x,width) in [(0,4),(6,2),(10,2),(15,4),(21,2),(26,2),(31,4),(38,2),(42,2)] as [(CGFloat,CGFloat)] {
            p.addRect(CGRect(x:r.minX+x,y:r.minY,width:width,height:r.height))
        }
        return p
    }
}

struct RacePips: View {
    let left: Int
    var body: some View {
        HStack(spacing:6) {
            ForEach(0..<FreeRaces.limit,id:\.self) { i in
                RoundedRectangle(cornerRadius:2).fill(i < FreeRaces.limit-left ? Palette.line : Palette.white).frame(height:8)
            }
        }.accessibilityHidden(true)
    }
}

// Where the count stands, shown after a race and never during one.
struct FreeRacePanel: View {
    let left: Int
    let prices: PassPrices?
    let offer: () -> Void

    var body: some View {
        Panel {
            RacePips(left:left)
            Text(left == 0 ? "That was your last free race" : left == 1 ? "1 free race left" : "\(left) free races left").font(.text(17,.bold))
            if left == 0 {
                Text("Your debriefs and the demo stay free.").font(.text(14)).foregroundColor(Palette.muted)
                Button("Keep your engineer",action:offer).buttonStyle(PrimaryButton())
            } else {
                Text((prices.map { "Then \($0.yearly) a year or \($0.monthly) a month. " } ?? "")+"We’ll never stop you mid-race.")
                    .font(.text(14)).foregroundColor(Palette.muted)
            }
        }
    }
}

struct FreeRacesDone: View {
    let prices: PassPrices?
    let offer: () -> Void
    let debriefs: () -> Void
    let demo: () -> Void
    let connection: () -> Void

    var body: some View {
        ScrollView {
            HStack {
                Text("APEX RADIO").font(.display(24,.black)).accessibilityLabel("Apex Radio")
                Spacer()
                Button("Connection",action:connection).buttonStyle(LinkButton(line:false))
            }.frame(height:44).padding(.horizontal,20)
            VStack(alignment:.leading,spacing:14) {
                RacePips(left:0)
                HeadlineText(text:"Free races done",largest:72).frame(height:136)
                Text("Your engineer is ready when you are. Your debriefs and the demo stay free.")
                    .font(.text(16)).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
                Button(prices.map { "See plans from \($0.monthly)" } ?? "See plans",action:offer).buttonStyle(PrimaryButton())
                Button("Open my debriefs",action:debriefs).buttonStyle(QuietButton(wide:true))
                Button("Run the demo",action:demo).buttonStyle(LinkButton()).frame(maxWidth:.infinity)
            }.padding(.horizontal,20).padding(.top,66)
        }.foregroundColor(Palette.white).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
