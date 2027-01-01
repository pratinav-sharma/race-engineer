import SwiftUI

struct RadioView: View {
    @ObservedObject var radio: Radio
    @State private var phrases = false
    @State private var choosing = false
    @State private var wheel = false
    private var b: Board { radio.board }

    private var questions: [Question] {
        // Overtake mode only exists on 2026 cars.
        Question.allCases.filter { $0 != .overtake || !b.overtake.isEmpty }
    }
    private var mic: (title: String, detail: String) {
        if radio.locked { return ("Radio off","Your free races are done. It returns with the season pass.") }
        if radio.talking { return radio.listening ? ("Listening","Ask your question") : ("One moment","The mic is opening") }
        if !radio.handsFree {
            guard b.connected else { return ("Mic off","You can talk once race data arrives") }
            return ("Talk to your engineer",radio.talkButton.map { "Press \($0.name), or tap here" } ?? "Tap here and ask")
        }
        if radio.authorizing { return ("Checking permissions","Allow the microphone and speech recognition") }
        if radio.listening { return ("Mic active",radio.noisyRoom ? "Say “Engineer” first" : "Try “battery”") }
        return b.connected ? ("Mic paused","It returns after the current call") : ("Mic waiting","It starts with race data")
    }

    var body: some View {
        Page {
            ScreenTitle(title:"Radio",detail:b.connected ? "\(b.position), lap \(b.lap)" : "")
            Button { radio.talk() } label: { HStack(spacing:14) {
                Image(systemName:radio.listening ? "mic.fill" : radio.handsFree || !b.connected ? "mic.slash" : "mic").font(.system(size:24,weight:.bold))
                    .frame(width:30).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:0) {
                    Text(mic.title).font(.display(27))
                    Text(mic.detail).font(.text(14))
                }
                Spacer(minLength:0)
            }
            .foregroundColor(radio.listening ? Palette.carbon : Palette.white)
            .padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(RoundedRectangle(cornerRadius:6).fill(radio.listening ? Palette.white : Palette.raised))
            .accessibilityElement(children:.combine)
            }.buttonStyle(PressStyle()).disabled(!b.connected || radio.locked).accessibilityHint("Opens the microphone for one question")
            if !radio.readerProblem.isEmpty {
                Text(radio.readerProblem).font(.text(14)).foregroundColor(Palette.amber).fixedSize(horizontal:false,vertical:true)
            }
            if !radio.prompt.isEmpty { Text(radio.prompt).font(.text(14)).foregroundColor(Palette.muted) }

            VStack(alignment:.leading,spacing:8) {
                SectionLabel("Ask your engineer")
                LazyVGrid(columns:[GridItem(.adaptive(minimum:78),spacing:8)],spacing:8) {
                    if radio.trial != nil {
                        ForEach(CoachQuestion.allCases,id:\.self) { q in
                            Button(q.rawValue) { radio.askCoach(q) }.buttonStyle(QuietButton(fill:true))
                        }
                    } else {
                    ForEach(questions,id:\.rawValue) { q in
                        Button(q.title) { radio.answer(q.rawValue,urgent:true) }.buttonStyle(QuietButton(fill:true))
                    }
                    Button("Tire life") { radio.askStrategy(.tires) }.buttonStyle(QuietButton(fill:true))
                    Button("Race plan") { radio.askStrategy(.racePlan) }.buttonStyle(QuietButton(fill:true))
                    Button("Fuel") { radio.askStrategy(.fuel) }.buttonStyle(QuietButton(fill:true))
                    Button("Safety car") { radio.askStrategy(.safetyCar) }.buttonStyle(QuietButton(fill:true))
                    Button("Rain") { radio.askStrategy(.rain) }.buttonStyle(QuietButton(fill:true))
                    Button("Rival tires") { radio.askStrategy(.rivals) }.buttonStyle(QuietButton(fill:true))
                    }
                }.disabled(!b.connected || radio.locked)
                if !radio.strategyStatus.isEmpty {
                    Text(radio.strategyStatus).font(.text(14)).foregroundColor(Palette.muted)
                }
            }
            VStack(alignment:.leading,spacing:8) {
                SectionLabel("Recent calls")
                if let latest = radio.transcript.first {
                    Text(latest).font(.display(26)).fixedSize(horizontal:false,vertical:true)
                    ForEach(Array(radio.transcript.dropFirst().enumerated()),id:\.offset) { item in
                        Rectangle().fill(Palette.line).frame(height:1)
                        Text(item.element).foregroundColor(Palette.muted)
                    }
                } else {
                    Text("Calls from your engineer appear here.").foregroundColor(Palette.muted)
                }
            }
            Panel {
                Toggle("Hands-free race radio",isOn:$radio.handsFree).disabled(radio.locked)
                Toggle("Require “Engineer” first",isOn:$radio.noisyRoom)
                Toggle("Important calls only",isOn:$radio.quiet)
                Toggle("Spotter: car left, car right",isOn:$radio.spotterCalls)
                Toggle("Mute voice",isOn:$radio.muted)
            }.font(.text(16)).tint(Palette.green)
            TalkRow(button:radio.talkButton) { wheel = true }
            VoiceRow(voice:radio.voice) { choosing = true }
            Panel {
                Text("Ask in your own words. These are examples.").font(.text(14)).foregroundColor(Palette.muted)
                DisclosureGroup("Things you can say",isExpanded:$phrases) {
                    VStack(alignment:.leading,spacing:8) {
                        Text("“Gap behind”, “Tires”, “Pit plan”, “Last lap”")
                        Text("“Should I push?” then “Why?”")
                        Text("“Am I catching him?” or “Is the car behind closing?”")
                        Text("“What if there’s a safety car?” or “What tires is he on?”")
                        Text("“Is it going to rain?” or “Should we go to inters?”")
                        Text("“Tire life” or “Can we make it to the end?”")
                        Text("“One stop or two?” for our race plan")
                        Text("“How’s my fuel?” or “Do I need to save fuel?”")
                        Text("“Pit loss twenty seconds” then “Undercut”")
                        Text("“Protect position” or “Reset strategy”")
                        Text("In time trial: “Where am I losing time?”, “How was that lap?” or “How’s the balance?”")
                        Text("“What changed?”, “Previous question” or “What did we decide?”")
                        Text("“Quiet”, “Normal radio” or “Stop listening”")
                    }.foregroundColor(Palette.muted).frame(maxWidth:.infinity,alignment:.leading).padding(.top,8)
                }
            }.tint(Palette.white)
            Text("The mic pauses during replies and switches off in the background. No audio is saved or uploaded.")
                .font(.text(13)).foregroundColor(Palette.muted)
        }
        .sheet(isPresented:$choosing) { VoicePage(radio:radio) }
        .sheet(isPresented:$wheel) { TalkPage(radio:radio) }
    }
}
