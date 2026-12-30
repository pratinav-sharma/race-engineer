import SwiftUI

// The rain call under the gaps on the race screen, while something else is the main call.
struct RainRow: View {
    let call: RainCall
    let short: Bool
    var body: some View {
        HStack(alignment:.top,spacing:8) {
            Image(systemName:"drop.fill").font(.system(size:14,weight:.bold)).foregroundColor(Palette.rain)
                .accessibilityHidden(true)
            VStack(alignment:.leading,spacing:0) {
                Text(call.advice.call).font(.text(short ? 13 : 15,.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if !short {
                    Text(call.advice.reason).font(.text(13)).foregroundColor(Palette.muted).lineLimit(1).truncationMode(.tail)
                }
            }
        }.padding(.bottom,short ? 6 : 10).accessibilityElement(children:.combine)
    }
}

// Rain chance by time, with the current tire call above it.
struct WeatherPanel: View {
    let board: Board
    let call: RainCall?
    let listen: () -> Void

    private struct Slot: Identifiable {
        let id: Int
        let name: String
        let weather, chance: Int
        var wet: Bool { weather >= 3 }
    }
    private var slots: [Slot] {
        let later = board.forecast.filter { $0.minutes > 0 }.prefix(5)
        return [Slot(id:0,name:"Now",weather:board.weather,chance:board.rain ? 100 : 0)] +
            later.map { Slot(id:Int($0.minutes),name:"\($0.minutes) min",weather:Int($0.weather),chance:Int($0.chance)) }
    }
    private static let names = ["Clear","Light cloud","Overcast","Light rain","Heavy rain","Storm"]
    private static let symbols = ["sun.max.fill","cloud.sun.fill","cloud.fill","cloud.drizzle.fill","cloud.heavyrain.fill","cloud.bolt.rain.fill"]
    private static func pick(_ list: [String], _ code: Int) -> String { list.indices.contains(code) ? list[code] : list[2] }

    private var title: String {
        if let call { return call.advice.call }
        let dry = !board.rain && !board.forecast.contains(where:RainPlan.falls)
        return Self.pick(Self.names,board.weather)+(dry ? ". No rain expected." : ".")
    }

    var body: some View {
        Panel {
            HStack(alignment:.top,spacing:8) {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.text(17,.bold)).fixedSize(horizontal:false,vertical:true)
                    if let call {
                        Text(call.advice.reason).font(.text(14)).foregroundColor(Palette.muted)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                }
                Spacer(minLength:0)
                Button(action:listen) {
                    Image(systemName:"speaker.wave.2.fill").frame(width:44,height:44).contentShape(Rectangle())
                }.buttonStyle(PressStyle()).accessibilityLabel("Hear the rain call")
            }
            HStack(spacing:6) {
                ForEach(slots) { slot in
                    VStack(spacing:4) {
                        Image(systemName:Self.pick(Self.symbols,slot.weather)).font(.system(size:20)).frame(height:26)
                            .foregroundColor(slot.wet ? Palette.rain : Palette.muted)
                        Text(slot.id == 0 ? (slot.wet ? "Wet" : "Dry") : "\(slot.chance)%").font(.display(20)).frame(height:22)
                            .foregroundColor(slot.wet ? Palette.rain : Palette.white)
                        Text(slot.name).font(.text(12)).foregroundColor(Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth:.infinity)
                    .accessibilityElement(children:.ignore)
                    .accessibilityLabel("\(slot.name), \(Self.pick(Self.names,slot.weather))" + (slot.id == 0 ? "" : ", \(slot.chance) percent chance of rain"))
                }
            }
        }
    }
}
