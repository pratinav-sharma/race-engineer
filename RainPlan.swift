import Foundation

// When rain arrives, which tires suit the track, and which lap to change on.
// The game reports the weather but not how wet the track is, so lap times decide.
struct RainPlan {
    // Slicks and intermediates are equal at about 110% of a normal dry lap,
    // Pirelli's figure. The other limits are starting estimates to calibrate.
    static let crossover = 1.10, dryAgain = 1.08
    static let likely = 60, possible = 30
    static let freshFor: Int32 = 1 // Laps that a completed lap still describes the track.

    enum Rubber: String {
        case slick = "slicks", inter = "inters", wet = "wets"
        init?(_ compound: Int32) {
            switch compound {
            case 7: self = .inter
            case 8: self = .wet
            case 16...18: self = .slick
            default: return nil
            }
        }
    }

    private struct Pace { let rubber: Rubber; let ms: Int; let lap: Int32 }
    private struct Entry {
        var lap: Int32 = 0
        var since: Int32 = 0 // First full lap these tires can be judged on.
        var rubber: Rubber?
        var sawStart = false, dirty = false, pitted = false, outLap = false
        var inLane = false // Crossed the line in the pit lane, still on the same visit.
        var lastSlick: Int?
        var base = [Int]() // Recent clean laps on a dry track.
        var latest: Pace?
        func fresh(_ laps: Int32 = RainPlan.freshFor) -> Bool { latest.map { lap-$0.lap <= laps } ?? false }
        var normal: Int? { base.isEmpty ? nil : base.sorted()[base.count/2] }
    }
    private var session: UInt64 = 0
    private var driver: Int32 = -1
    private var last = 0.0
    private var clock = 0.0 // Runs only while the race does.
    private var entries = [Entry](repeating:Entry(),count:Int(MAX_CARS))
    private var wetPace: Int? // Our best clean lap on intermediates since the rain began.
    private var rained = false
    private var phase: Int32 = -1 // 0 dry, then the game's rain codes.
    private var phaseLap: Int32 = 0
    private var onset: (minutes: Int, at: Double, exact: Bool)?

    private static func phase(_ weather: Int32) -> Int32 { weather >= Int32(LIGHT_RAIN) ? weather : 0 }

    // MARK: Watching the race

    mutating func observe(_ state: Race, packet: Int, at time: Double) {
        var r = state
        if session != r.uid || driver != r.player {
            self = RainPlan()
            session = r.uid
            driver = r.player
        }
        guard r.race != 0, fresh(&r,1,time) != 0 else { return }
        let gap = time-last
        if r.paused == 0, gap > 0, gap < 1 { clock += gap }
        if gap < 0 || gap >= 1 { for i in entries.indices { entries[i].sawStart = false; entries[i].dirty = true } }
        last = time
        guard r.paused == 0 else { return }
        if packet == 1 { trackForecast(r) }
        if packet == 2 || packet == 7 { trackPace(&r,packet:packet,at:time) }
    }

    private mutating func trackForecast(_ r: Race) {
        let now = Self.phase(r.weather)
        if now > 0, phase == 0 { wetPace = nil } // A new shower, with its own pace.
        if now != phase || r.lap < phaseLap {
            phase = now
            phaseLap = r.lap
        }
        if now > 0 { rained = true }
        guard now == 0, let (point,_) = Self.firstRain(r) else { onset = nil; return }
        // A sample turning wet while we watch pins the arrival. Found already wet,
        // its time is only the latest the rain should start.
        if let old = onset {
            if old.minutes != point.minutes {
                onset = (Int(point.minutes),clock+Double(point.minutes)*60,point.minutes < Int32(old.minutes))
            }
        } else {
            onset = (Int(point.minutes),clock+Double(point.minutes)*60,false)
        }
    }

    private static func points(_ state: Race) -> [Forecast] {
        var r = state
        return (0..<max(0,r.forecasts)).map { forecastAt(&r,$0) }.sorted { $0.minutes < $1.minutes }
    }
    static func falls(_ p: Forecast) -> Bool {
        (p.weather >= Int32(LIGHT_RAIN) && p.chance >= Int32(possible)) || p.chance >= Int32(likely)
    }
    // The first likely rain, or failing that the first possible rain, and the time of the sample before it.
    private static func firstRain(_ r: Race) -> (Forecast,Int)? {
        let all = points(r).filter { $0.minutes > 0 }
        guard let i = all.firstIndex(where:{ $0.chance >= Int32(likely) }) ?? all.firstIndex(where:falls) else { return nil }
        return (all[i],i > 0 ? Int(all[i-1].minutes) : 0)
    }
    // Minutes until it dries, if it then stays dry for the next sample too.
    private static func firstDry(_ r: Race) -> Int? {
        let all = points(r).filter { $0.minutes > 0 }
        guard let i = all.firstIndex(where:{ !falls($0) }), i+1 >= all.count || !falls(all[i+1]) else { return nil }
        return Int(all[i].minutes)
    }
    private static func heaviest(_ r: Race, within minutes: Int32) -> Int32 {
        points(r).filter { $0.minutes > 0 && $0.minutes <= minutes && falls($0) }.map(\.weather).max() ?? 0
    }

    private mutating func trackPace(_ r: inout Race, packet: Int, at time: Double) {
        let disturbed = r.caution != 0 || r.red != 0
        for slot in entries.indices {
            let car = carAt(&r,Int32(slot))
            var e = entries[slot]
            defer { entries[slot] = e }
            guard car.active != 0, car.lap > 0 else { e = Entry(); continue }
            let rubber = Rubber(car.compound)
            if packet == 2, car.lap == e.lap+1, e.lap > 0 {
                let ms = Int(car.lastMS)
                if e.sawStart, !e.dirty, !e.pitted, !e.outLap, let rubber, (20_000...600_000).contains(ms) {
                    e.latest = Pace(rubber:rubber,ms:ms,lap:car.lap)
                    if rubber == .slick, e.lap > 1, phase == 0 {
                        // After rain, a lap is dry pace if it matches the old one. With none, as
                        // after a wet start, wait until the times stop falling.
                        let dry = e.normal.map { Double(ms) <= Double($0)*1.02 } ??
                            (r.lap-phaseLap > 3 && e.lastSlick.map { abs(ms-$0)*100 <= $0 } == true)
                        if !rained || dry {
                            e.base.append(ms)
                            if e.base.count > 3 { e.base.removeFirst() }
                        }
                        e.lastSlick = ms
                    }
                    if slot == Int(r.player), rubber == .inter, phase > 0 { wetPace = min(wetPace ?? ms,ms) }
                }
                e.outLap = e.pitted
                e.inLane = e.pitted && car.pit != 0
                e.pitted = false
                e.sawStart = true
                e.dirty = false
                e.lap = car.lap
            } else if packet == 2, car.lap != e.lap {
                // A flashback or a gap in the data. Keep the dry pace, not the partial lap.
                e = Entry(lap:car.lap,since:e.lap == 0 ? car.lap : car.lap+1,rubber:rubber,base:e.base)
            }
            if rubber != e.rubber, e.rubber != nil { e.since = car.lap+1 }
            if car.pit == 0 { e.inLane = false }
            if rubber != e.rubber { e.dirty = e.dirty || (e.rubber != nil && !e.pitted && !e.outLap); e.rubber = rubber }
            e.dirty = e.dirty || disturbed || (slot == Int(r.player) && r.invalidLap != 0)
            e.pitted = e.pitted || (car.pit != 0 && !e.inLane)
        }
    }

    // MARK: Reading the evidence

    // Our last clean lap against our own dry pace.
    private func slowdown(_ r: Race, on rubber: Rubber, within laps: Int32 = freshFor) -> Double? {
        let me = entries[Int(r.player)]
        guard let latest = me.latest, latest.rubber == rubber, me.fresh(laps), let normal = me.normal else { return nil }
        return Double(latest.ms)/Double(normal)
    }

    // Milliseconds a lap that cars on other tires are gaining, after allowing for
    // how quick each car was in the dry.
    private func advantage(of other: Rubber, over mine: Rubber, _ r: Race) -> (ms: Int, cars: Int)? {
        let all = entries.indices.filter { entries[$0].fresh() }
        let theirs = all.filter { entries[$0].latest?.rubber == other }
        var ours = all.filter { entries[$0].latest?.rubber == mine }
        if ours.contains(Int(r.player)) { ours = [Int(r.player)] }
        guard !theirs.isEmpty, !ours.isEmpty else { return nil }
        let normalized = (theirs+ours).allSatisfy { entries[$0].normal != nil }
        func middle(_ slots: [Int]) -> Int {
            let values = slots.map { entries[$0].latest!.ms-(normalized ? entries[$0].normal! : 0) }.sorted()
            return values[values.count/2]
        }
        return (middle(ours)-middle(theirs),theirs.count)
    }
    // One quick car could be a fluke, so it must be much quicker.
    private func faster(_ other: Rubber, than mine: Rubber, _ r: Race) -> (ms: Int, cars: Int)? {
        advantage(of:other,over:mine,r).flatMap { $0.ms >= ($0.cars >= 2 ? 500 : 3000) ? $0 : nil }
    }
    private static func describe(_ gain: (ms: Int, cars: Int), on rubber: Rubber) -> String {
        "\(gain.cars) car\(gain.cars == 1 ? "" : "s") on \(rubber.rawValue) \(gain.cars == 1 ? "is" : "are") \(String(format:"%.1f",Double(gain.ms)/1000))s a lap faster."
    }

    private func lapMS(_ r: Race) -> Double {
        let me = entries[Int(r.player)]
        if let ms = me.latest?.ms ?? me.normal { return Double(ms) }
        return (20_000...600_000).contains(r.lastMS) ? Double(r.lastMS) : 90_000
    }
    private func lap(in seconds: Double, _ r: Race) -> Int {
        let into = r.trackLength > 0 ? min(max(Double(r.lapDistance)/Double(r.trackLength),0),1) : 0
        return Int(r.lap)+Int(into+seconds*1000/lapMS(r))
    }

    private static func has(_ rubber: Rubber, _ state: Race, at time: Double) -> Bool {
        var r = state
        guard r.seen.12 > 0, time-r.seen.12 < 15 else { return true } // Unknown, so don't rule it out.
        return (0..<Int32(TYRE_SETS)).contains {
            let set = tyreSetAt(&r,$0)
            return set.available != 0 && set.fitted == 0 && Rubber(set.compound) == rubber
        }
    }

    // MARK: Deciding

    private struct Rain { let minutes, lap, chance: Int; let heavy: Bool }
    private func coming(_ r: Race) -> Rain? {
        guard phase == 0, let (point,before) = Self.firstRain(r), let onset else { return nil }
        let seconds = min(max(onset.at-clock,Double(before)*60),Double(point.minutes)*60)
        let lap = lap(in:seconds,r)
        guard lap < Int(r.total) else { return nil }
        // Say the tighter time only once we have watched the forecast move.
        let minutes = onset.exact ? max(1,Int((seconds/60).rounded(.up))) : Int(point.minutes)
        return Rain(minutes:minutes,lap:lap,chance:Int(point.chance),heavy:point.weather >= Int32(HEAVY_RAIN))
    }

    private static func ready(_ state: Race, _ time: Double) -> Bool {
        var r = state
        return fresh(&r,1,time) != 0 && fresh(&r,2,time) != 0 && fresh(&r,7,time) != 0 && r.race != 0 && r.active != 0 &&
            r.paused == 0 && r.red == 0 && r.pit == 0 && r.lap > 0 && r.lap <= r.total && (0..<Int32(MAX_CARS)).contains(r.player)
    }

    func call(_ r: Race, plan: SafetyCarPlan, lapsLeft: Int?, at time: Double) -> RainCall? {
        guard session == r.uid, driver == r.player, phase >= 0, Self.ready(r,time), let mine = Rubber(r.compound) else { return nil }
        if phase == 0 && mine == .slick {
            if !soaked(r) || coming(r).map({ $0.chance >= Self.likely }) == true { return before(r,plan:plan,lapsLeft:lapsLeft) }
        }
        let after = Int(r.total-r.lap)
        guard after >= 1 else { return RainCall(mine == .slick ? .late : .right,.stayOut,"Stay out.","Final lap.") }
        return change(r,from:mine,plan:plan,at:time)
    }

    // The rain has stopped but slicks are still slow.
    private func soaked(_ r: Race) -> Bool {
        rained && phase == 0 && (slowdown(r,on:.slick).map { $0 > 1.04 } == true || faster(.inter,than:.slick,r) != nil)
    }

    // Dry track, slicks on. Stretch the stint so one stop covers the rain too.
    private func before(_ r: Race, plan: SafetyCarPlan, lapsLeft: Int?) -> RainCall? {
        guard let rain = coming(r) else { return nil }
        let until = rain.lap-Int(r.lap)
        let kind = rain.heavy ? "Heavy rain" : "Rain"
        let when = "within \(rain.minutes) minute\(rain.minutes == 1 ? "" : "s")"
        let detail = "\(rain.chance)% chance, around lap \(rain.lap)."
        guard rain.chance >= Self.likely else {
            return RainCall(.possible,.monitor,"Possible rain \(when).",detail,overrides:false)
        }
        if let planned = plan.owed(r), planned <= rain.lap+1, until <= 6 {
            let wear = Int(r.wear)
            let lasts = wear < SafetyCarPlan.wornOut && lapsLeft.map { $0+2 >= until } ?? (wear+4*until < 75)
            if lasts {
                return RainCall(.hold,.stayOut,"Stay out. \(kind) likely by lap \(rain.lap).",
                                "Stretch these tires and make one stop for \(rain.heavy ? "wets" : "inters"). \(rain.chance)% chance of rain.",
                                say:"\(kind) likely \(when). Stay out, don't take new slicks.")
            }
            return RainCall(.likely,.monitor,"\(kind) likely \(when).",
                            detail+" These tires won't last until then, so keep the lap \(planned) stop.",overrides:false)
        }
        return RainCall(rain.minutes > 15 ? .far : .likely,.monitor,"\(kind) likely \(when).",detail,overrides:false)
    }

    private func change(_ r: Race, from mine: Rubber, plan: SafetyCarPlan, at time: Double) -> RainCall {
        let heavy = phase >= Int32(HEAVY_RAIN), storm = phase == Int32(STORM)
        let inPhase = Int(r.lap-phaseLap) // Laps since the weather last changed.
        // Once the safety car is coming in, a stop costs nearly full time again.
        let live = Self.cheap(r)
        let worn = Int(r.wear) >= SafetyCarPlan.wornOut
        let dryIn = phase > 0 ? Self.firstDry(r) : nil
        let staysHeavy = heavy && Self.heaviest(r,within:5) >= Int32(HEAVY_RAIN)
        let slow = slowdown(r,on:mine)
        let percent = slow.map { Int((($0-1)*100).rounded()) }
        let off = percent.map { $0 > 0 ? "Last lap was \($0)% off dry pace." : "Last lap was at dry pace." }

        func box(_ to: Rubber, _ why: String, gain: Int? = nil, least: Int) -> RainCall {
            order(r,to:to,why:why,gain:gain,least:least,plan:plan,at:time)
        }
        func quicker(_ to: Rubber) -> RainCall? {
            guard let gain = faster(to,than:mine,r) else { return nil }
            // Not worth a stop on this evidence alone. The other rules still apply.
            let call = box(to,Self.describe(gain,on:to),gain:gain.ms,least:1)
            return call.advice.move == .box ? call : nil
        }

        switch mine {
        case .slick:
            if heavy {
                let wets = staysHeavy && (advantage(of:.inter,over:.wet,r)?.ms ?? 0) < 500
                return box(wets ? .wet : .inter,storm ? "Storm. Slicks can't cope." : "Heavy rain. Slicks can't cope.",least:2)
            }
            if phase == 0 {
                // It is drying, so inters only pay if they win the stop back within a few laps.
                if let gain = faster(.inter,than:.slick,r), gain.ms*min(Int(r.total-r.lap),5) >= cost(r) {
                    return box(.inter,Self.describe(gain,on:.inter),least:3)
                }
                return RainCall(.right,.stayOut,"Stay out. Track is drying.",off ?? "Slicks are coming back.",
                                overrides:plan.owed(r) == nil && !worn)
            }
            let owed = plan.owed(r)
            if owed != nil, plan.needsChange(r), r.total-r.lap <= 2 { return box(.inter,"We still have to change tires.",least:1) }
            // Under caution a stop is cheap and the lap times say nothing.
            if live { return box(.inter,"Rain on track, and a stop costs less now.",least:3) }
            if let dryIn, dryIn <= 5, passes(r,slow:slow,dryIn:dryIn,plan:plan) {
                return RainCall(.early,.stayOut,"Stay out. Shower should pass.",
                                "Dry again within \(dryIn) minutes. Changing twice would cost more than slicks lose.",
                                say:"Light rain. Stay out, it should pass within \(dryIn) minutes.",overrides:!worn)
            }
            if worn { return box(.inter,"These are \(r.wear)% worn and it is raining.",least:3) }
            if let call = quicker(.inter) { return call }
            if let slow, slow >= Self.crossover, let off { return box(.inter,off+" Inters are quicker from about 10%.",least:3) }
            if slow == nil, r.lap-max(phaseLap,entries[Int(r.player)].since) >= 2 { return box(.inter,"Two laps of rain and no clean lap to judge slicks by.",least:3) }
            let others = entries.filter { $0.rubber == .inter }.count
            let judge = off ?? "No clean lap in the rain yet."
            if others > 0 {
                return RainCall(.watch,.stayOut,"Stay out for now.",
                                "\(others) car\(others == 1 ? " is" : "s are") on inters. \(judge) Inters pay from about 10%.",
                                say:"Stay out for now. First cars are on inters, watching their pace.")
            }
            return RainCall(.early,.stayOut,"Stay out for now.",judge+" Inters pay from about 10%.",
                            say:"Light rain. Stay out for now, slicks still work.")

        case .inter, .wet:
            let other: Rubber = mine == .inter ? .wet : .inter
            if phase == 0 {
                if let rain = coming(r), rain.chance >= Self.likely, rain.minutes <= 10 {
                    return RainCall(.right,.stayOut,"Stay out. More rain coming.",
                                    "Likely within \(rain.minutes) minutes. Slicks would need another stop.")
                }
                if let call = quicker(.slick) { return call }
                // Caution laps tell us nothing, so trust the last racing lap for longer.
                let pace = live ? slowdown(r,on:mine,within:5) : slow
                if let pace, pace <= (live ? 1.12 : Self.dryAgain) {
                    let gap = Int(((pace-1)*100).rounded())
                    return box(.slick,"The track is drying. We are only \(max(gap,0))% off dry pace.",least:live ? 3 : 5)
                }
                if mine == .wet, let call = quicker(.inter) { return call }
                return RainCall(.drying,.stayOut,"Stay out. Track is drying.",(off.map { $0+" Slicks pay below about 8%." }
                                ?? "Waiting for the first quick laps on slicks."),
                                say:"Rain has stopped. Stay on \(mine.rawValue) while it dries.")
            }
            if !heavy, Self.heaviest(r,within:10) < Int32(HEAVY_RAIN), let call = quicker(.slick) { return call }
            if mine == .inter {
                if heavy, staysHeavy {
                    if let call = quicker(other) { return call }
                    if storm, inPhase >= 1 || live { return box(.wet,"Storm conditions, with more to come.",least:4) }
                    let me = entries[Int(r.player)]
                    if let best = wetPace, let ms = me.latest?.ms, me.latest?.rubber == .inter,
                       me.fresh(), Double(ms) >= Double(best)*Self.crossover {
                        return box(.wet,"Inters have lost \(String(format:"%.1f",Double(ms-best)/1000))s a lap as the rain got heavier.",least:4)
                    }
                }
            } else {
                let worse = Self.heaviest(r,within:10) >= Int32(HEAVY_RAIN)
                if let call = quicker(other) { return call }
                if !heavy, !worse, inPhase >= 1 || live { return box(.inter,"The rain has eased. Inters suit light rain better.",least:5) }
            }
            if worn {
                if let dryIn, dryIn <= 10 {
                    return RainCall(.right,.stayOut,"Stay out. Save these tires.","Worn, but it should dry within \(dryIn) minutes. Stop once, for slicks.")
                }
                return box(mine,"These are \(r.wear)% worn and the rain is staying.",least:5)
            }
            let outlook = dryIn.map { "Rain should stop within \($0) minutes." } ?? "No dry spell in the forecast yet."
            return RainCall(.right,.stayOut,"Stay out. Right tires.",outlook,say:"Stay out. These are the right tires.")
        }
    }

    // A short shower costs two stops, on and off, or one more than planned if a stop
    // is still owed. Slicks lose only what they give up to inters.
    private func passes(_ r: Race, slow: Double?, dryIn: Int, plan: SafetyCarPlan) -> Bool {
        let measured = advantage(of:.inter,over:.slick,r)?.ms ?? 0
        let paced = slow.map { ($0-Self.crossover)*lapMS(r) } ?? 0
        let wetLaps = Double(dryIn)*60_000/lapMS(r)+2 // The track stays wet for a while after.
        guard wetLaps < Double(r.total-r.lap) else { return false }
        return max(Double(measured),paced)*wetLaps < Double((plan.owed(r) == nil ? 2 : 1)*cost(r))
    }
    private static func cheap(_ r: Race) -> Bool { (r.caution == 1 || r.caution == 2) && r.returning == 0 }
    private func cost(_ r: Race) -> Int {
        let green = r.pitLossMS > 0 ? Int(r.pitLossMS) : SafetyCarPlan.typicalLoss
        return Self.cheap(r) ? Int(Double(green)*SafetyCarPlan.cautionShare) : green
    }

    private func order(_ r: Race, to wanted: Rubber, why: String, gain: Int?, least: Int, plan: SafetyCarPlan, at time: Double) -> RainCall {
        let lap = plan.boxLap(r), after = Int(r.total)-lap
        let mine = Rubber(r.compound)
        // On the right tires for the rain, a stop that won't pay changes nothing.
        let stay: RainCall.Key = mine == .slick ? .late : .right
        var rubber = wanted
        if !Self.has(rubber,r,at:time) {
            // Worn tires of the right type still beat fresh ones of the wrong type.
            let fallback: Rubber? = rubber == mine ? nil : rubber == .wet ? .inter : rubber == .inter ? .wet : nil
            guard let fallback, fallback != mine, Self.has(fallback,r,at:time) else {
                return RainCall(stay,.stayOut,"Stay out.","No \(rubber.rawValue) left. "+why)
            }
            rubber = fallback
        }
        // A stop we owe anyway does not need to win its time back.
        let due = plan.owed(r) != nil && mine == .slick
        let paysBack = due || gain.map { $0*after >= cost(r) } ?? (after >= least)
        guard after >= 1, paysBack else {
            return RainCall(stay,.stayOut,"Stay out.","Too few laps left to win back the stop. "+why)
        }
        var name = rubber.rawValue
        if rubber == .slick {
            let choice = plan.nextSet(r,laps:after,at:time)
            if choice.known && choice.compound == nil { return RainCall(stay,.stayOut,"Stay out.","No slicks left. "+why) }
            name = choice.compound.map(SafetyCarPlan.name) ?? name
        }
        let exit = SafetyCarPlan.rejoin(r,loss:cost(r)).map { " Rejoin near P\($0.position) if nobody else stops." } ?? ""
        let key: RainCall.Key = rubber == .slick ? .slicks : rubber == .inter ? .intermediates : .wets
        return RainCall(key,.box,"Box \(SafetyCarPlan.when(lap,r)) for \(name).",why+exit)
    }

    // The safety car answer when weather decides it. Nil leaves it to the dry plan.
    func underCaution(_ state: Race, plan: SafetyCarPlan, lapsLeft: Int?, at time: Double) -> Advice? {
        let live = state.caution == 1 || state.caution == 2
        guard live || state.caution == 0, let now = call(state,plan:plan,lapsLeft:lapsLeft,at:time) else { return nil }
        if now.forecast {
            guard now.key == .hold, let rain = coming(state), rain.lap-Int(state.lap) <= 4 else { return nil }
            return Advice(.stayOut,live ? "Stay out." : "Stay out if there's a safety car.",
                          "Rain likely by lap \(rain.lap). New slicks would waste the stop.")
        }
        if live { return now.advice }
        var r = state
        r.caution = 1
        guard let then = call(r,plan:plan,lapsLeft:lapsLeft,at:time) else { return nil }
        guard then.advice.move == .box else { return Advice(.stayOut,"Stay out if there's a safety car.",then.advice.reason) }
        let tires = then.advice.call.components(separatedBy:" for ").last ?? "new tires."
        return Advice(.box,"Box for \(tires.dropLast()) if there's a safety car.",then.advice.reason)
    }

    // Answers "is it going to rain?" at any time.
    func answer(_ r: Race, current: RainCall?) -> Advice {
        if let current { return current.advice }
        if r.rain != 0 {
            let names = ["Light rain now.","Heavy rain now.","Storm now."]
            let name = names[min(max(Int(r.weather)-LIGHT_RAIN,0),2)]
            return Advice(.monitor,name+(Self.firstDry(r).map { " Should stop within \($0) minutes." } ?? " No dry spell in the forecast yet."),
                          "From the game's forecast.")
        }
        guard let far = Self.points(r).last?.minutes, far > 0 else {
            return Advice(.hold,"No weather forecast yet.","The game has not sent one for this session.")
        }
        // The pit lane and stale tire data also leave no current call.
        if let rain = coming(r) {
            return Advice(.monitor,"\(rain.chance >= Self.likely ? "Rain likely" : "Possible rain") within \(rain.minutes) minute\(rain.minutes == 1 ? "" : "s").",
                          "\(rain.chance)% chance, around lap \(rain.lap).")
        }
        if Self.firstRain(r) != nil { return Advice(.monitor,"No rain before the finish.","The forecast has rain, but after the race should end.") }
        return Advice(.monitor,"No rain expected for \(far) minutes.","The game's forecast can change. I'll call it if it does.")
    }
}

// Speaks a weather decision once, when it changes and has held briefly.
struct RainRadio {
    private var session: UInt64 = 0
    private var key: RainCall.Key?
    private var stops: Int32 = 0
    private var at = -Double.infinity
    private var pending: (key: RainCall.Key?, since: Double)?

    private static let orders: Set<RainCall.Key> = [.intermediates,.wets,.slicks]

    // Something else, such as the safety car call, already said it.
    mutating func announced(_ key: RainCall.Key, _ r: Race, at time: Double) {
        self.key = key
        session = r.uid
        stops = r.stops
        at = time
        pending = nil
    }

    // Returns the line to speak. Box orders may talk over a routine lap call.
    mutating func next(_ call: RainCall?, race r: Race, at time: Double, clear: Bool, order: Bool, quiet: Bool) -> String? {
        if session != r.uid { self = RainRadio(); session = r.uid; stops = r.stops }
        // The stop is done, so the call that asked for it is over.
        if r.stops != stops { stops = r.stops; key = call?.key == .right ? .right : nil; pending = nil }
        guard call?.key != key else { pending = nil; return nil }
        guard let waiting = pending, waiting.key == call?.key, time >= waiting.since else {
            pending = (call?.key,time)
            return nil
        }
        let box = call.map { Self.orders.contains($0.key) } ?? false
        let takeBack = key.map { Self.orders.contains($0) } ?? false
        // The forecast can flicker. An order rests on finished laps, so it waits less.
        guard time-waiting.since >= (box ? 1 : call == nil && !takeBack ? 6 : 2) else { return nil }
        let line: String?
        switch call?.key {
        // The rain went away before the stop was made, so take the order back.
        case nil, .far, .possible, .likely, .hold:
            if takeBack { line = "Stay out. The rain has stopped." }
            else if call == nil { line = key == .likely || key == .hold ? "Rain is no longer expected soon." : nil }
            else { line = [.likely,.hold].contains(call?.key) ? call?.spoken : nil }
        case .late: line = takeBack ? call?.spoken : nil
        case .right: line = key == nil ? nil : call?.spoken
        default: line = call?.spoken
        }
        guard let line, !quiet || box || takeBack else {
            key = call?.key
            pending = nil
            return nil
        }
        guard box ? order : clear && (takeBack || time-at >= 8) else { return nil }
        key = call?.key
        at = time
        pending = nil
        return line
    }
}
