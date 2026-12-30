import SwiftUI

// Our plan against the best alternative, drawn as stints on one race-length bar.
struct RacePlanPanel: View {
    let plan: RacePlan.Choice
    let lap: Int
    let listen: () -> Void
    private var advice: Advice { plan.advice(at:lap) }

    var body: some View {
        Panel {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:4) {
                    SectionLabel("Our race plan")
                    Text(advice.call).font(.text(17,.bold)).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:8)
                Button(action:listen) {
                    Image(systemName:"speaker.wave.2.fill").frame(width:44,height:44).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityLabel("Hear the race plan")
            }
            row(plan.best,"Plan",strong:true)
            if let other = plan.other { row(other,difference,strong:false) }
            Text(advice.reason).font(.text(14)).foregroundColor(Palette.muted).fixedSize(horizontal:false,vertical:true)
        }.animation(Motion.slide,value:plan)
    }

    private var difference: String {
        let seconds = Int((plan.margin ?? 0).rounded())
        return seconds == 0 ? "Level" : seconds > 0 ? "+\(seconds)s" : "−\(-seconds)s"
    }

    private func row(_ option: RacePlan.Option, _ note: String, strong: Bool) -> some View {
        HStack(spacing:10) {
            Text(plan.title(option)).font(.text(14,.semibold)).frame(width:76,alignment:.leading)
            GeometryReader { space in
                let scale = space.size.width/CGFloat(max(plan.total,1))
                ZStack(alignment:.leading) {
                    Rectangle().fill(Palette.raised)
                    ForEach(Array(plan.stints(option).enumerated()),id:\.offset) { item in
                        let stint = item.element, name = Self.name(stint.compound)
                        let width = max(CGFloat(stint.to-stint.from)*scale-2,2)
                        Rectangle().fill(Palette.tire(name)).frame(width:width)
                            .overlay { if width > 16 { Text(name.prefix(1)).font(.display(15,.bold)).foregroundColor(Palette.carbon) } }
                            .offset(x:CGFloat(stint.from)*scale)
                    }
                    Rectangle().fill(Palette.white).frame(width:3,height:28)
                        .overlay { Rectangle().stroke(Palette.carbon,lineWidth:1) }
                        .offset(x:CGFloat(max(lap-1,0))*scale-1)
                }
            }.frame(height:20)
            Text(note).font(.display(17,.bold)).frame(width:46,alignment:.trailing)
        }
        .foregroundColor(strong ? Palette.white : Palette.muted)
        .opacity(strong ? 1 : 0.7)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("\(plan.title(option)), \(note)")
    }

    private static func name(_ compound: Int32) -> String { compound == 16 ? "Soft" : compound == 17 ? "Medium" : "Hard" }
}
