import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// The call on the race screen, the setup path and the sign-in requests.
@main struct CallTests {
    static func board(_ change: (inout Board) -> Void = { _ in }) -> Board {
        var b = Board()
        b.connected = true; b.session = 1; b.racing = true
        b.lapNumber = 10; b.total = 29; b.place = 5
        b.wear = [20,22,18,19]
        change(&b)
        return b
    }

    static func main() throws {
        calls()
        alerts()
        demo()
        headline()
        setup()
        try account()
        print("Race call, setup and account checks passed.")
    }

    static func show(_ t: inout CallTracker, _ b: Board, _ s: RaceSituation? = nil, advice: Advice? = nil,
                     pit: PitAssessment? = nil, forecast: TireForecast? = nil, tactics: Bool = true,
                     demo: Bool = false, at time: Double) -> RaceCall {
        t.observe(b,situation:s,advice:advice,pit:pit,forecast:forecast,tactics:tactics,demo:demo,at:time)
    }

    static func calls() {
        var t = CallTracker()
        precondition(show(&t,Board(),at:0) == .waiting)
        precondition(show(&t,board(),at:1).kind == .hold)
        precondition(show(&t,Board(),at:5).kind == .offline)
        precondition(show(&t,Board(),demo:true,at:5).kind == .finish)

        // A red flag outranks everything. Planned stops outrank tactics.
        let attack = Advice(.attack,"Use battery on the next straight.","Reason.")
        let stopping = board { $0.stopLap = 10; $0.lastStopLap = 12 }
        precondition(show(&t,stopping,advice:attack,at:6).kind == .box)
        precondition(show(&t,stopping,advice:attack,at:6).headline == "Box this lap")
        var red = stopping; red.red = true
        precondition(show(&t,red,advice:attack,at:7).kind == .redFlag)
        precondition(show(&t,board(),advice:attack,at:8).kind == .attack)
        let order = Advice(.box,"Box next lap for hards.","Reason.")
        precondition(show(&t,board { $0.stopLap = 11 },advice:order,at:8.5).headline == "Box next lap for hards")
        let next = board { $0.stopLap = 11; $0.lastStopLap = 12 }
        precondition(show(&t,next,at:9).headline == "Planned stop next lap")

        // The live decision replaces the wait under caution. A prepared one is never an order.
        var s = RaceSituation(session:1,driver:0,lap:10,position:5,total:29,goal:.automatic)
        s.caution = true
        let yellow = board { $0.caution = 1 }
        precondition(show(&t,yellow,s,at:10).kind == .caution)
        s.safetyCar = Advice(.box,"Box this lap for hards.","Reason.")
        precondition(show(&t,yellow,s,at:11).kind == .box)
        precondition(show(&t,yellow,s,tactics:false,at:11).kind == .caution)
        precondition(show(&t,yellow,s,advice:s.safetyCar,tactics:false,at:11).kind == .box)
        s.safetyCar = Advice(.stayOut,"Stay out.","Reason.")
        precondition(show(&t,yellow,s,at:12).headline == "Stay out")
        let maybe = Advice(.box,"Box for hards if there's a safety car.","Reason.")
        precondition(show(&t,board(),advice:maybe,at:13).kind == .hold)
        precondition(show(&t,board(),advice:Advice(.box,"Car behind has pitted. Box this lap for hards.",""),at:13).kind == .box)

        // Rain decides first. It replaces a dry stop, and settled weather leaves room for tactics.
        s = RaceSituation(session:1,driver:0,lap:10,position:5,total:29,goal:.automatic)
        s.weather = RainCall(.hold,.stayOut,"Stay out. Rain likely by lap 12.","Reason.")
        precondition(show(&t,stopping,s,at:12.1).headline == "Stay out. Rain likely by lap 12")
        precondition(show(&t,stopping,s,tactics:false,at:12.2).headline == "Box this lap")
        s.weather = RainCall(.intermediates,.box,"Box this lap for inters.","Reason.")
        precondition(show(&t,board(),s,advice:attack,at:12.3).kind == .box)
        s.weather = RainCall(.likely,.monitor,"Rain likely within 5 minutes.","Reason.",overrides:false)
        precondition(show(&t,stopping,s,at:12.4).headline == "Box this lap" && show(&t,board(),s,at:12.5).kind == .hold)
        s.weather = RainCall(.right,.stayOut,"Stay out. Right tires.","Reason.")
        let wet = board { $0.rain = true }
        precondition(show(&t,wet,s,at:12.6).kind == .rain && show(&t,wet,s,advice:attack,at:12.7).kind == .attack)

        // Tires that reach the finish are not a warning.
        let two = TireForecast(lapsLeft:2,reason:"Reason.",reached:false)
        precondition(show(&t,board(),forecast:two,at:14).kind == .tires)
        precondition(show(&t,board { $0.lapNumber = 28 },forecast:two,at:15).kind != .tires)

        // A car right behind is never described as no threat, even before the call settles.
        var fresh = CallTracker(), chased = RaceSituation(session:1,driver:0,lap:10,position:5,total:29,goal:.automatic)
        chased.behind = 600; chased.charge = 60
        precondition(show(&fresh,board(),chased,at:1).reason == "A car is close. Updating the call.")
        precondition(show(&fresh,board(),chased,at:3).kind == .defend)

        // A standing tactic settles before it shows, then holds through a brief change.
        var close = RaceSituation(session:1,driver:0,lap:10,position:5,total:29,goal:.automatic)
        close.ahead = 800; close.behind = 2500; close.charge = 80; close.wing = 0; close.wear = 20
        var defend = close; defend.behind = 700
        t = CallTracker()
        precondition(show(&t,board(),close,at:20).kind != .attack)
        precondition(show(&t,board(),close,at:21.6).kind == .attack)
        precondition(show(&t,board(),defend,at:21.8).kind == .attack)
        precondition(show(&t,board(),defend,at:23.4).kind == .defend)
        precondition(show(&t,board(),defend,tactics:false,at:23.5).kind == .hold)
    }

    static func alerts() {
        var t = CallTracker()
        _ = show(&t,board { $0.penaltySeconds = 5 },at:0)
        precondition(show(&t,board { $0.penaltySeconds = 5 },at:1).kind != .penalty)
        precondition(show(&t,board { $0.penaltySeconds = 10 },at:2).headline == "+5 second penalty")
        precondition(show(&t,board { $0.penaltySeconds = 10 },at:11).kind == .penalty)
        precondition(show(&t,board { $0.penaltySeconds = 10 },at:12).kind != .penalty)
        // A dropped damage packet must not make old damage look new.
        _ = show(&t,board { $0.penaltySeconds = 10; $0.wingLeft = 6 },at:30)
        _ = show(&t,board { $0.penaltySeconds = 10; $0.wear = nil },at:41)
        precondition(show(&t,board { $0.penaltySeconds = 10; $0.wingLeft = 6 },at:42).kind != .damage)
    }

    // The built-in demo runs through the real decoder and ends in every expected state.
    static func demo() {
        var race = Race(), plan = SafetyCarPlan(), tracker = CallTracker(), kinds = Set<String>()
        for tick in 0..<360 {
            var bytes = [UInt8](repeating:0,count:1460)
            let time = 10+Double(tick)/10
            for id: Int32 in [1,6,7,10,11,12,2,3] {
                let n = demoPacket(Int32(tick),id,&bytes,1460)
                if n > 0 { _ = feed(&race,bytes,n,time) }
            }
            plan.observe(race,lapsLeft:nil,at:time)
            var situation = RaceSituation.read(race,at:time,goal:.automatic)
            situation?.safetyCar = plan.advice(race,at:time)
            let b = Board(race,time,trends:(nil,nil))
            precondition(b.connected && b.total > 0 && b.season == Int(race.format))
            kinds.insert("\(show(&tracker,b,situation,at:time).kind)")
        }
        precondition(kinds.isSuperset(of:["caution","box","damage","penalty"]),"\(kinds)")
    }

    static func headline() {
        let measure: (String,Double) -> Double = { Double($0.count)*$1*0.42 }
        let short = Headline.fit("Box this lap",width:350,height:230,measure:measure)
        let long = Headline.fit("Consider the undercut if they stay out",width:350,height:230,measure:measure)
        precondition(short.lines.joined(separator:" ") == "BOX THIS LAP" && short.size > long.size)
        for fit in [short,long] {
            precondition(fit.lines.allSatisfy { measure($0,fit.size) <= 350 })
            precondition(Double(fit.lines.count)*fit.size*0.88 <= 230)
        }
        precondition(Headline.fit("",width:350,height:230,measure:measure).lines.isEmpty)
        precondition(Headline.fit("Safety car",width:0,height:0,measure:measure).size == 30)
    }

    static func setup() {
        func first(_ accounts: Bool, _ signedIn: Bool, _ welcomed: Bool, _ device: Device?, _ address: String) -> SetupStep {
            .first(accounts:accounts,signedIn:signedIn,welcomed:welcomed,device:device,address:address)
        }
        precondition(first(true,false,false,nil,"") == .welcome)
        precondition(first(false,false,false,nil,"") == .welcome)
        precondition(first(true,true,true,nil,"") == .device)
        precondition(first(true,true,true,.ps5,"") == .steps)
        // A returning player goes straight to driving.
        precondition(first(true,true,true,.xbox,"192.168.1.42") == .ready)
        precondition(first(false,false,true,.pc,"192.168.1.42") == .ready)
        precondition(SetupStep.ready.arrival == .race && SetupStep.steps.arrival == .celebrate)
        precondition(SetupStep.code.arrival == .wait && SetupStep.voice.arrival == .wait)
        precondition(SetupStep.afterDevice(live:false,voiceChosen:false,voices:true) == .voice)
        precondition(SetupStep.afterDevice(live:false,voiceChosen:true,voices:true) == .steps)
        precondition(SetupStep.afterDevice(live:false,voiceChosen:false,voices:false) == .steps)
        precondition(SetupStep.afterDevice(live:true,voiceChosen:false,voices:true) == .connected)
    }

    static func account() throws {
        precondition(AccountConfig(url:"",key:"",email:true) == nil && AccountConfig(url:"http://a.example",key:"k",email:true) == nil)
        // No way to sign in means no accounts.
        precondition(AccountConfig(url:"https://a.example",key:"k") == nil)
        let api = AccountAPI(config:AccountConfig(url:"https://a.example",key:"public",email:true)!)
        func body(_ r: URLRequest) -> [String:Any] {
            (try? JSONSerialization.jsonObject(with:r.httpBody ?? Data())) as? [String:Any] ?? [:]
        }
        let send = api.request(.sendCode(email:"a@b.co"))
        precondition(send.url?.absoluteString == "https://a.example/auth/v1/otp" && send.httpMethod == "POST")
        precondition(send.value(forHTTPHeaderField:"apikey") == "public" && body(send)["email"] as? String == "a@b.co")
        let verify = api.request(.verify(email:"a@b.co",code:"481602"))
        precondition(verify.url?.path == "/auth/v1/verify" && body(verify)["token"] as? String == "481602")
        precondition(body(verify)["type"] as? String == "email")
        precondition(api.request(.refresh("r")).url?.absoluteString == "https://a.example/auth/v1/token?grant_type=refresh_token")
        precondition(api.request(.apple(token:"t",nonce:"n")).url?.query == "grant_type=id_token")

        let now = Date(timeIntervalSince1970:1000)
        let reply = Data(#"{"access_token":"a","refresh_token":"r","expires_in":3600,"user":{"email":"a@b.co"}}"#.utf8)
        let session = try AccountAPI.session(reply,now:now)
        precondition(session.refresh == "r" && session.email == "a@b.co" && session.expires == now.addingTimeInterval(3600))

        // Player data goes out as that player, and a saved race replaces its earlier copy.
        let saved = PlayerSettings.Saved(settings:PlayerSettings(goal:.attack,quiet:true),changed:50)
        let push = api.request(.saveSettings(token:"t",saved))
        precondition(push.url?.absoluteString == "https://a.example/rest/v1/settings?on_conflict=user_id")
        precondition(push.value(forHTTPHeaderField:"Authorization") == "Bearer t")
        precondition(push.value(forHTTPHeaderField:"Prefer")?.contains("merge-duplicates") == true)
        let row = String(decoding:push.httpBody ?? Data(),as:UTF8.self)
        let kept = try AccountAPI.settings(Data("[\(row)]".utf8)), none = try AccountAPI.settings(Data("[]".utf8))
        precondition(kept == saved && none == nil)
        let report = try JSONDecoder().decode(Debrief.self,from:Data(#"{"session":18446744073709551615,"player":3,"laps":[],"result":3,"terminalPosition":4}"#.utf8))
        let store = api.request(.saveDebrief(token:"t",report))
        precondition(body(store)["session"] as? String == "18446744073709551615" && body(store)["user_id"] == nil)
        let back = try AccountAPI.debrief(Data("[\(String(decoding:store.httpBody!,as:UTF8.self))]".utf8))
        precondition(back == report)
        precondition(api.request(.loadDebrief(token:"t")).url?.query == "select=report&order=saved_at.desc&limit=1")
        precondition(api.request(.delete(token:"t")).url?.path == "/rest/v1/rpc/delete_account")

        // The stand-in answers like the real service, one player at a time.
        let fake = TestAccounts(defaults:UserDefaults(suiteName:"apex.tests")!)
        _ = try? fake.answer(.delete(token:"A@b.co"))
        precondition((try? fake.answer(.verify(email:"A@b.co",code:"000000"))) == nil)
        let player = try AccountAPI.session(fake.answer(.verify(email:"A@b.co",code:TestAccounts.code)),now:now)
        precondition(player.email == "A@b.co")
        _ = try fake.answer(.saveSettings(token:player.access,saved))
        _ = try fake.answer(.saveDebrief(token:player.access,report))
        let mine = try AccountAPI.settings(fake.answer(.loadSettings(token:player.access)))
        let race = try AccountAPI.debrief(fake.answer(.loadDebrief(token:player.access)))
        let other = try AccountAPI.settings(fake.answer(.loadSettings(token:"c@d.co")))
        precondition(mine == saved && race == report && other == nil)
        _ = try fake.answer(.delete(token:player.access))
        let gone = try AccountAPI.debrief(fake.answer(.loadDebrief(token:player.access)))
        precondition(gone == nil)

        // Choices saved before the spotter existed still load, with it on.
        let older = try JSONDecoder().decode(PlayerSettings.self,from:Data(#"{"goal":"\#(RaceGoal.attack.rawValue)","quiet":true,"noisyRoom":false,"tactics":true,"useAI":true}"#.utf8))
        precondition(older == saved.settings && older.spotter)

        // Only a real change counts, and signing out lets the next account's choices win.
        let shelf = SettingsShelf(defaults:UserDefaults(suiteName:"apex.tests")!)
        shelf.keep(.init())
        precondition(!shelf.note(PlayerSettings(),at:now) && shelf.note(saved.settings,at:now))
        precondition(shelf.saved.changed == 1000 && shelf.saved.settings.goal == .attack)
        shelf.release()
        precondition(shelf.saved.changed == 0 && shelf.saved.settings == saved.settings)

        // Only a refused renewal signs the player out. An outage does not.
        func failure(_ status: Int, _ call: AccountAPI.Call) -> AccountError? {
            do { try AccountAPI.check(status,for:call); return nil } catch { return error as? AccountError }
        }
        precondition(failure(200,.refresh("r")) == nil && failure(400,.refresh("r")) == .signedOut)
        precondition(failure(401,.refresh("r")) == .server && failure(403,.refresh("r")) == .server)
        precondition(failure(503,.refresh("r")) == .server && failure(429,.refresh("r")) == .tooMany)
        precondition(failure(403,.verify(email:"",code:"")) == .badCode)
        precondition(AccountAPI.looksLikeEmail("a@b.co") && !AccountAPI.looksLikeEmail("a@b") && !AccountAPI.looksLikeEmail("a b@c.co"))
    }
}
