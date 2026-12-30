import SwiftUI
import UIKit

// One color, one meaning. Solid red is reserved for "do this now".
enum Palette {
    static let carbon = Color(red:0.047,green:0.055,blue:0.071)
    static let panel = Color(red:0.090,green:0.106,blue:0.129)
    static let raised = Color(red:0.141,green:0.165,blue:0.200)
    static let line = Color(red:0.227,green:0.263,blue:0.310)
    static let edge = Color(red:0.420,green:0.463,blue:0.518)
    static let muted = Color(red:0.667,green:0.706,blue:0.757)
    static let white = Color(red:0.961,green:0.969,blue:0.980)
    static let red = Color(red:0.882,green:0.071,blue:0.106)
    static let yellow = Color(red:1.000,green:0.839,blue:0.039)
    static let amber = Color(red:1.000,green:0.635,blue:0.227)
    static let green = Color(red:0.239,green:0.863,blue:0.518)
    static let purple = Color(red:0.741,green:0.580,blue:1.000)
    static let rain = Color(red:0.490,green:0.722,blue:1.000)

    static func tire(_ name: String) -> Color {
        switch name {
        case "Soft": return Color(red:1.000,green:0.275,blue:0.314)
        case "Medium": return yellow
        case "Hard": return .white
        case "Intermediate": return green
        case "Wet": return Color(red:0.298,green:0.616,blue:1.000)
        default: return muted
        }
    }
}

extension Font {
    enum Heavy: String { case bold = "SairaCondensed-Bold", extra = "SairaCondensed-ExtraBold", black = "SairaCondensed-Black" }
    enum Plain: String { case regular = "Saira-Regular", semibold = "Saira-SemiBold", bold = "Saira-Bold" }
    // Headlines and live numbers are sized to their space, so they stay fixed.
    static func display(_ size: CGFloat, _ weight: Heavy = .extra) -> Font {
        .custom(weight.rawValue,fixedSize:size).monospacedDigit()
    }
    static func text(_ size: CGFloat, _ weight: Plain = .regular) -> Font {
        .custom(weight.rawValue,size:size,relativeTo:.body)
    }
}

extension RaceCall.Kind {
    var field: Color {
        switch self {
        case .box: return Palette.red
        case .attack: return Palette.white
        case .caution: return Palette.yellow
        case .defend, .hold, .pitLane, .paused, .finish, .offline, .waiting: return Palette.raised
        case .tires, .fuel, .damage, .penalty, .rain: return Palette.panel
        case .redFlag: return Palette.carbon
        }
    }
    var ink: Color {
        switch self {
        case .attack, .caution: return Palette.carbon
        case .tires, .fuel, .damage, .penalty: return Palette.amber
        case .rain: return Palette.rain
        default: return Palette.white
        }
    }
    var light: Bool { self == .attack || self == .caution }
    var symbol: String {
        switch self {
        case .box: return "b.square"
        case .attack: return "arrow.up"
        case .defend: return "shield"
        case .hold: return "equal"
        case .fuel: return "fuelpump.fill"
        case .tires, .damage, .penalty: return "exclamationmark.triangle"
        case .caution, .redFlag: return "flag"
        case .rain: return "drop"
        case .pitLane: return "wrench.and.screwdriver"
        case .paused: return "pause"
        case .finish: return "flag.checkered"
        case .offline, .waiting: return "wifi.slash"
        }
    }
}

// The diagonal cut below the call, or beside it when the phone is on its side.
struct CallField: Shape {
    var sideways = false
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to:CGPoint(x:rect.minX,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX,y:rect.minY))
        if sideways {
            p.addLine(to:CGPoint(x:rect.maxX-40,y:rect.maxY))
        } else {
            p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY-38))
        }
        p.addLine(to:CGPoint(x:rect.minX,y:rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let width: CGFloat = 25, lean = rect.height
        var x = rect.minX-lean
        while x < rect.maxX {
            p.move(to:CGPoint(x:x,y:rect.maxY))
            p.addLine(to:CGPoint(x:x+lean,y:rect.minY))
            p.addLine(to:CGPoint(x:x+lean+width,y:rect.minY))
            p.addLine(to:CGPoint(x:x+width,y:rect.maxY))
            p.closeSubpath()
            x += width*2
        }
        return p
    }
}

struct FieldBackground: View {
    let kind: RaceCall.Kind
    var sideways = false
    var body: some View {
        if kind == .redFlag {
            ZStack {
                Palette.white
                Stripes().fill(Palette.red)
                CallField(sideways:sideways).fill(Palette.carbon).padding(10)
            }.clipShape(CallField(sideways:sideways))
        } else {
            CallField(sideways:sideways).fill(kind.field)
        }
    }
}

// Tight, evenly set lines at the largest size that fits.
struct HeadlineText: View {
    let text: String
    var largest: CGFloat = 128
    var body: some View {
        GeometryReader { space in
            let fit = Headline.fit(text,width:Double(space.size.width),height:Double(space.size.height),largest:Double(largest)) {
                Self.width($0,$1)
            }
            VStack(alignment:.leading,spacing:0) {
                ForEach(fit.lines.indices,id:\.self) { i in
                    Text(fit.lines[i]).font(.display(CGFloat(fit.size),.black)).fixedSize()
                        .frame(height:CGFloat(fit.size*0.88))
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
    private static func width(_ line: String, _ size: Double) -> Double {
        let font = UIFont(name:Font.Heavy.black.rawValue,size:CGFloat(size)) ?? .systemFont(ofSize:CGFloat(size),weight:.black)
        return Double((line as NSString).size(withAttributes:[.font:font]).width)
    }
}

struct TireBadge: View {
    let name: String
    var body: some View {
        Text(name.prefix(1)).font(.display(17)).foregroundColor(Palette.white)
            .frame(width:34,height:34)
            .background(Circle().fill(Color.black))
            .overlay(Circle().strokeBorder(Palette.tire(name),lineWidth:5))
            .accessibilityHidden(true)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment:.leading,spacing:10) { content }
            .frame(maxWidth:.infinity,alignment:.leading).padding(14)
            .background(RoundedRectangle(cornerRadius:6).fill(Palette.panel))
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(17,.bold)).foregroundColor(enabled ? .white : Palette.muted)
            .frame(maxWidth:.infinity,minHeight:50).padding(.horizontal,12)
            .background(RoundedRectangle(cornerRadius:6).fill(enabled ? Palette.red : Palette.raised))
            .modifier(Pressable(pressed:configuration.isPressed))
    }
}

struct QuietButton: ButtonStyle {
    var fill = false
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(15,.semibold)).foregroundColor(enabled ? Palette.white : Palette.edge)
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth:fill || wide ? .infinity : nil,minHeight:wide ? 50 : 44).padding(.horizontal,fill ? 4 : 12)
            .background(RoundedRectangle(cornerRadius:6).fill(fill ? Palette.raised : Color.clear))
            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(fill ? Color.clear : Palette.edge,lineWidth:1))
            .contentShape(Rectangle())
            .modifier(Pressable(pressed:configuration.isPressed))
    }
}

struct Segments<Value: Hashable>: View {
    let options: [(name: String, value: Value)]
    @Binding var selection: Value
    var base = Palette.panel
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing:0) {
            ForEach(options.indices,id:\.self) { i in
                let on = options[i].value == selection
                Button { withAnimation(still ? nil : Motion.slide) { selection = options[i].value } } label: {
                    Text(options[i].name).font(.text(15,.bold))
                        .foregroundColor(on ? Palette.carbon : Palette.muted)
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background {
                            if on { RoundedRectangle(cornerRadius:4).fill(Palette.white).matchedGeometryEffect(id:"on",in:space) }
                        }.contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(3).background(RoundedRectangle(cornerRadius:6).fill(base))
    }
}

struct ScreenTitle: View {
    let title: String
    var detail = ""
    var body: some View {
        HStack(alignment:.firstTextBaseline) {
            Text(title.uppercased()).font(.display(38,.black)).foregroundColor(Palette.white)
                .accessibilityLabel(title).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(detail).font(.display(20,.bold)).foregroundColor(Palette.muted)
        }.frame(height:44)
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.text(14,.semibold)).foregroundColor(Palette.muted).accessibilityAddTraits(.isHeader)
    }
}

// Shared page frame for every tab except the race screen.
struct Page<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) { content }
                .font(.text(15)).foregroundColor(Palette.white)
                .padding(.horizontal,20).padding(.vertical,8)
        }
    }
}

// Quick, firm movement. With Reduce Motion on, pages fade instead of sliding.
enum Motion {
    static let slide = Animation.spring(response:0.38,dampingFraction:0.88)
    static let quick = Animation.easeOut(duration:0.18)
    static func page(forward: Bool, still: Bool) -> AnyTransition {
        guard !still else { return .opacity }
        return .asymmetric(insertion:.move(edge:forward ? .trailing : .leading).combined(with:.opacity),
                           removal:.move(edge:forward ? .leading : .trailing).combined(with:.opacity))
    }
    static func call(still: Bool) -> AnyTransition {
        still ? .opacity : .asymmetric(insertion:.offset(x:-28).combined(with:.opacity),removal:.opacity)
    }
}

@MainActor enum Haptics {
    private static let tap = UIImpactFeedbackGenerator(style:.light)
    static func press() { tap.impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// Every button gives the same small press and tap.
struct Pressable: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.scaleEffect(pressed && !still ? 0.97 : 1).opacity(pressed ? 0.8 : 1)
            .animation(Motion.quick,value:pressed)
            .onChange(of:pressed) { down in if down { Haptics.press() } }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(Pressable(pressed:configuration.isPressed))
    }
}

struct LinkButton: ButtonStyle {
    var line = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(15,.semibold)).underline(line)
            .foregroundColor(enabled ? Palette.white : Palette.edge)
            .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            .modifier(Pressable(pressed:configuration.isPressed))
    }
}
