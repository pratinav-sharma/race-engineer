# Apex Radio 0.7.0 — 2026 season telemetry, tire life, pit strategy and race debrief

**2026 Season Pack:** Apex reads UDP format 2026 as well as 2025 and detects which one the game sends. Format 2026 adds 24-car grids, active aero and overtake mode. In a 2026 car the DRS readout becomes Aero and an Overtake readout appears. Tap **Overtake** or ask “Do I have overtake?” Attack advice mentions overtake mode when it is available but never depends on it. This was built from EA's specification and tested with synthetic packets. It has not yet been checked against a live 2026 session.

Use one of the two paths below. The phone runs independently after installation. The Mac receiver is a standalone alternative if signing takes time. Choose one destination in the game.

## Finding your way around

The first launch asks which device you play on and shows the exact settings to enter. It moves on by itself when the game sends data. Later launches go straight to **Ready to race**, and the setup page returns if your iPhone's address has changed.

- **Race** shows one large call and its reason. Solid red means act now. Turn the phone sideways to prop it by the TV.
- **Strategy** has our race plan, the pit plan, rejoin estimate, undercut and overcut, race goal, **Advise me** and tactics settings.
- **Radio** has the question buttons, recent calls, hands-free, mute and voice settings.
- **Debrief** has the engineer's scorecard, the position chart and the lap list.
- Tap the connection label at the top of Race for the address, demos, **Restart**, **Record** and **Set up a device**.

Player accounts are built but not live yet. When you run from Xcode, sign in with any email and the code 123456 to try them. See [ACCOUNTS.md](ACCOUNTS.md).

## Free races and the season pass

Players get 3 free races with everything unlocked, then a season pass at $19.99 a year or $2.99 a month.

- **What counts:** a race, once Apex has covered half of its laps. The demo, practice, qualifying and failed connections never count, and reconnecting to the same race doesn't count twice.
- **Never mid-race:** a race that uses the last free one runs to its end. The next live session shows **Free races done**. A race started with a pass also finishes if the pass ends midway. Debriefs and the demo stay free.
- **Reinstalling** doesn't reset the count, because it is kept in the iPhone's Keychain. A different iPhone starts with 3.

`ApexPassOn` in Info.plist is the switch, and it is off. With it off, a release build has no limit. A build run from Xcode uses a stand-in for the App Store: the same screens and rules, and nothing is charged. **Test build: start over with 3 free races** on the connection page resets it.

To sell it for real:

1. Create two auto-renewing subscriptions in one group in App Store Connect, with the IDs `dev.pratinav.ApexRadio.pass.yearly` and `dev.pratinav.ApexRadio.pass.monthly`. The app shows whatever prices are set there.
2. Put the privacy policy address in `ApexPrivacyURL`. The Privacy button is hidden until then, and Apple requires it.
3. Turn on `ApexPassOn` and test a purchase, a renewal and Restore purchases with an Apple sandbox account. This path has not been run yet.

## Try the new features in 58 seconds

1. Turn on **Hands-free race radio**, grant permissions and select **Run strategy demo** from the connection page. Six simulated laps run through the real decoder. The longer fourth lap begins about 18 seconds in.
2. On lap four, wait for the lap call to finish. Say “Undercut”. When Apex asks how many seconds the stop costs, answer “Twenty seconds” within 15 seconds. With **Require “Engineer” first**, prefix both phrases with “Engineer”. You can also open **Strategy**, choose 20 seconds and tap Undercut.
3. Expect an estimated P8 exit with room on both sides. Try “And the other one?” to compare an overcut. Try “Tire life” or “Can we make it to the end?” The demo is scripted and its result does not depend on your choices.
4. Open **Demo debrief** after the P5 finish. Look for the engineer's scorecard, the places gained after the lap-four stop and pace changes between clean laps. Exit demo to receive PS5 data. The rehearsal leaves the saved live report intact.

## The engineer's scorecard

After a race, Debrief lists each pit call the engineer made, whether you followed it, and how many places it won or lost. The total counts only calls you followed, and each rival counts once.

- A stop drops you down the order until others stop too, so Apex doesn't score it straight away. Each rival is settled a full lap after both cars have made the same number of stops, or at the flag. Rivals that had already stopped are compared as if you had paid for your stop.
- Staying out is compared only with cars that stopped while the call was live. If nobody did, it changed nothing.
- **Followed** means a stop by the end of the next lap for a box call, or no stop until green for “Stay out” under caution. An attack counts as followed when the battery goes to overtake. Telemetry can't show whether you followed a defend call, so those never count in the total.
- A flashback takes back the calls made after the point it returns to. A red flag or a retirement leaves open calls unscored.
- It can't tell you how the other choice would have gone. This is tested with synthetic races and hasn't been checked against a recorded one.

To score a new kind of call, pass its `Advice` to `score(_:about:)` in `Apex.swift` where it is spoken. Calls that go through `report(_:for:topic:usedAI:)` are scored already.

## Time trial coach

Start a time trial and the Race screen becomes a coach. No extra setup is needed. 20 Hz works, and 60 Hz catches shorter lockups.

- **While you drive** it shows the live gap to your best lap and one thing to work on. Just before that corner it says so in a few words, such as “Next corner. Brake 10 meters later.” If the corner comes back quicker, it tells you what you gained.
- **After each lap** you hear the gap, the corner that cost most and the fix.
- **Debrief** keeps the latest session's last 12 laps: a track map drawn from your own driving, the time lost in every corner, and your braking point, slowest speed and throttle against your best pass.
- **Ask** “Where am I losing time?”, “How was that lap?”, “What’s my ideal lap?” or “How’s the balance?”

Every corner is compared with your own best pass through it, not with a model or another driver. The best lap and best corners on each track are kept on the iPhone, separately for wet and dry. A corner where you went outside track limits never counts as a best. After an invalid lap's first cut, later corners don't either. One corner is worked on for up to three laps before Apex moves on.

**Limits.** Lockups, wheelspin, understeer and oversteer come from the slip of each tire. The limits in `CoachLimits` are starting estimates and have not been checked against real driving. Corners are named by type and sector because the game doesn't send turn numbers. The rival's lap time is shown, but not their driving. Record a time trial to help set the limits. Recordings made before this version don't contain the slip data.

Try it without the game from the connection page: **Run time trial demo, 2 min**. Lap two locks up at the third corner and lap three fixes it.

## Talk from the wheel

Press a button on your wheel or controller, wait for the tone and ask. It works with hands-free on or off, and without saying “Engineer”.

1. In the game open Settings, then **Controls, Vibration and Force Feedback**, and give **UDP Action 1** a button you don't use. Any of the 12 UDP actions works.
2. In Apex open **Radio**, then **Wheel button**. Go on track and press it. Apex saves it.

Tap and ask, or hold the button while you talk and let go to get the answer sooner. A second press cancels, or sends what you have already said. The press cuts off the engineer, except over a safety car or red flag. Lap calls, tactics, damage and penalties wait until you are done. An answer comes right away rather than at the next straight. If Apex does not understand, it asks once more. Two falling notes mean it heard nothing within six seconds.

After a press Apex reads questions more loosely than in hands-free, so “um, give me the gap” works. The throttle, brake and pause buttons cannot be used. Buttons come from the game's own `BUTN` event, so nothing plugs into the phone.

## Safety car pit calls

Apex prepares a decision every lap and says it with the alert: “Safety car. Box this lap for hards.” or “Safety car. Stay out.” It re-checks while the caution lasts and speaks again only if the answer changes for three seconds. If racing is about to resume before you have stopped, it takes the box call back. Ask “What if there’s a safety car?” while green, “Should we box?” during one, and “Why?” for the reason.

- **Box** when a planned stop is due within three laps or its lap has passed without one (new tires under a red flag settle it), a spare set is rated to reach the finish, or the current tires will not. With no stop planned, Apex suggests one under a full safety car only if it costs no position with two seconds to spare.
- **Stay out** when it is too early, the tires are under five laps old with the planned stop some way off, racing is about to resume, there are too few laps left with both compounds used, or track position is worth more.
- **Tires** come from the sets the game says you have left. Apex picks the fastest rated to the finish and a different compound if you have used only one.
- **Pit loss** is measured from any car’s green-flag stop: in-lap plus out-lap minus two of its normal laps. It is remembered for each track. Your own spoken or selected figure takes priority. Until a stop is measured, Apex assumes 22 seconds.
- **Limits.** A stop under caution is assumed to cost 60% of a green one. That figure is an estimate and needs checking in real races. Rejoin positions assume nobody else stops. There is no call in the wet. Turning off **Proactive tactics** leaves only the plain alert, and the Mac receiver always gives the plain alert.

## Our race plan

From lap three Apex works out its own plan and says it once: “One stop. Hards on lap 14.” Ask “One stop or two?” or “How many stops?” any time, and “Why?” for the time gained over the alternative. **Strategy** draws both side by side. Apex speaks again only when the stop count, tires or lap really change, and waits to see an odd lap twice unless a stop is close.

- **How it decides.** It tries every lap for no more stops, one or two, with the sets the game says are left. It uses your own wear per lap, each set’s pace against the fitted one as the game reports it, and the measured pit loss. Tires you have not driven yet are scaled from yours by the laps the game rates them for. Your clean laps adjust how much wear costs you.
- **Everything follows it.** The pit plan, lap calls, safety car call and rival calls use this lap and tire in place of the game’s. If the two differ by more than a lap, “Why?” says what the game suggests. The game’s plan is used until ours is ready and whenever ours is not available: in the wet, under a red flag, or if no combination reaches the finish.
- **Limits.** Stints end by 70% wear, or 85% if nothing else works. A further stop has to win three seconds to be chosen, because traffic is not simulated. Two dry compounds are required except in sprints and very short races where the game plans no stop, or once you have run intermediates or wets. The time lost to wear (about 0.6 seconds a lap at 30%, 1.4 at 50%) the direction of the game’s tire pace figure and spotting a sprint from the weekend list are starting estimates that need checking against a recorded race. The Mac receiver still uses the game’s plan.

## Rival pit calls

Apex watches the cars directly ahead and behind and speaks up as they enter the pit lane, if they were within ten seconds of you.

- **Car behind pits.** Within three seconds and with your stop due in the next five laps, expect “Car behind has pitted. Box this lap for hards.” to cover the undercut. Otherwise it is “Stay out” or “No need to cover yet”.
- **Car ahead pits.** With your stop due, expect “Push now” to use the clear road, or a box call if your tires are at 65% wear or your stop is due this lap.
- **What tires is he on?** gives compound and age for both neighbors. “Why?” adds stops and how they compare with yours.

A box call stays on screen and in the lap call until you stop or its lap passes. Apex learns where the pit entry is from the cars it sees turning in, so it says “next lap” once you are past it. Until then it assumes 400 metres before the line.

Calls wait for a clear moment and are dropped after ten seconds. A box order cuts off a routine lap call. Quiet mode keeps only the box calls. There are none on lap one or the last lap, during a caution or in the wet, and drive-through and stop-go penalties are ignored. The gap and lap limits are starting estimates. The 58-second strategy demo includes a rival stop at about 8 seconds.

## Rain calls

Apex reads the game's own forecast and warns once when rain is likely, with the time and the lap. If your planned stop falls just before the rain, it says “Stay out, don't take new slicks”, so one stop covers both. A chance under 60% is shown but not acted on.

The game reports the weather, not how wet the track is, so lap times decide the tire change:

- **Slicks to inters** when cars on inters are at least 0.5s a lap faster than you, or your lap is 10% slower than your dry pace. Pirelli puts the real crossover at 110 to 112%. Two rivals must agree, or one must be 3s faster. Heavy rain calls it straight away.
- **Inters to wets** when cars on wets are faster, your inters have lost 10% since the rain began, or a storm has lasted a lap.
- **Back to slicks** when cars on slicks are faster, or you are within 8% of your dry pace, unless more rain is likely within ten minutes.
- **Stay out** through a shower due to pass within five minutes unless slicks lose more than the extra stop costs, and when too few laps remain to win back the stop.

Rival pace is compared with each car's own dry laps. Laps with a stop, an out lap, a caution or a penalty for track limits on your car don't count. Under a safety car the stop is cheap, so light rain is enough to change. Calls name only tires you still have, and running inters or wets lifts the two-compound rule. Ask “Is it going to rain?” or “Should we go to inters?” at any time. Except for the crossover, the limits are starting estimates and need a recorded wet race. The 102-second **Rain demo** on the connection page runs through every step.

## Spotter

In a race, Apex says “Car left.” or “Car right.” as a car draws alongside, “Both sides.” when you are three wide, and “Clear.” once there is room. If it stays there, “Still left.” repeats every five seconds. An amber bar fills that edge of the Race screen for as long as the car is there. Turn it off with **Spotter** on the Radio page. **Important calls only** keeps it on.

- **When it speaks.** It reads every car's position from the game's motion packet. A car counts as alongside when its centre is within 5.5 metres of yours lengthways and 7 metres sideways. A car that is closing is called up to 0.3 seconds sooner, to cover the time the words take. Once called, a car has to drop further away before it is cleared. A car passing at more than 20 metres a second is not called.
- **Going first.** The calls are prepared when the voice loads and the sound output is started as a car comes near. A new car pauses whatever the engineer is saying, which then carries on. “Clear.” waits for the engineer, and is dropped after two seconds.
- **Silent** during cautions, in the pits, in a spin, below 8 metres a second and outside races. It has no left or right for a car on a bridge or facing the other way.
- **Checked** against a recorded 2026 race start, where left and right agree with the steering. Not yet tried in a live race, and the distances are starting estimates. The Mac receiver has no spotter.

Both demos include it: a car on the right about 21 seconds into the 36-second demo, and a pass about 42 seconds into the strategy demo.

## Fuel calls

Apex weighs the tank at each timing line, works out what a clean lap burns and compares it with the laps left.

- **Short:** “Fuel is half a lap short. Lift and coast.” If that isn't enough it says so three laps later, and every lap near the end.
- **Saving works:** “Fuel is on target. Keep lifting.” Then “Fuel is good now. No more lifting.”, but only once there is enough to go back to your normal pace.
- **Plenty:** one “Fuel is good to the end. No need to lift.” inside the last five laps of a race of ten or more.
- **Ask any time:** “How's my fuel?”, “Do I need to save fuel?” or the **Fuel** button. “Why?” gives your burn and the target per lap in kilos. The fuel number on Race turns amber when you are short.

Laps behind a safety car, through the pits, rewound or in different weather are left out, and a lapped car needs fewer laps. Until a lap is measured, answers use the game's own figure and there are no unprompted calls. An unprompted warning needs two clean laps, one if the game's figure also says short, or three if it says you're fine. Quiet mode keeps only the short warnings, and turning off **Proactive tactics** stops them all. The tolerance and wording are starting estimates that need checking in real races. The Mac receiver has no fuel calls.

## How to use these features in a race

- **Tires** reads current wear. **Tire life** estimates full laps until any wheel reaches 65% wear, a planning threshold only. The estimate needs at least three timing line observations on the same set. Each wheel uses its highest wear rate over the last two or three comparable dry laps. Stale, erratic or flat readings, a pit visit, invalid lap, caution or damage change interrupt estimation. For finish questions Apex counts the current lap in full. It cannot predict a puncture or confirm mandatory stops.
- **Where would we rejoin?** uses your measured total green-flag time loss from a stop, including lane transit, in whole seconds from 5 to 90. Say “Pit loss twenty seconds” with your own figure. A bare number works only in the short clarification window. Your figure resets with the session, restart or signal loss, and the measured one then returns. The stop-now estimate sums current same-lap intervals until they bracket your loss and assumes other cars continue at their present gaps. Missing data can prevent a projection. A neighbor within two seconds counts as tight. The game’s estimate for its planned lap is shown separately.
- **Undercut** and **Overcut** screen a rival within two seconds near the game window. Apex needs two complete clean laps with that car, usable tire life and fresh damage. Losing at least 0.2s twice with room on exit can favor stopping first. Gaining at least 0.2s twice with enough tire life and a confirmed window can favor staying out if the rival pits. These are experimental screens. Fresh-tire gains, rival decisions and future traffic remain unknown. Automatic stop reminders follow the game plan.
- **What changed?** compares the latest readings with your last topic. **What about now?** checks that topic again. **Previous question** revisits the prior topic. **What did we decide?** recalls the last tactical choice in the past tense. Apex keeps up to four structured topics in memory for less than three minutes across at most one lap change. It clears context on interruptions such as cautions and flashbacks. This is limited voice-command support. No microphone audio or conversation transcripts are stored.
- **Race debrief** appears after a recorded lap. The latest report is saved locally without requiring packet recording. It shows positions, biggest changes, lap times, pit visits and incidents. Pace comparisons exclude partial, opening, invalid and incident laps and require matching compounds and weather category. Missing final times stay blank. Treat the finish position as observed telemetry, subject to classification changes.

## Test the radio and tactical calls

1. Open **Engineer voice** and press **Radio check** with mute off. On iOS 18 or later Apex downloads a natural voice once over Wi-Fi (about 171 MB) and then speaks every line on the iPhone without internet, including live numbers. The iPhone voice speaks until that is ready, and steps in for any line that doesn't start within 1.5 seconds. Tap a name under **Engineer voice** to hear it and pick it. New players also choose once during setup. Pick **iPhone voice** to use an installed male English voice instead. Automatic prefers British English. Enhanced and Premium appear only when installed. For optional pre-rendered ElevenLabs or Google Neural2 calls see the [offline voice pack guide](voicepacks/README.md). No provider audio or credentials are bundled.
2. Enable **Hands-free race radio**, grant the two permissions and start the **36-second demo**. In the first eight seconds say “Should I push?” or tap **Advise me**. The simulated car is P6, inside a second of the car ahead. Ask “Why?” before the safety car appears at nine seconds. The explanation comes from the supporting telemetry for the last valid call.
3. Open **Strategy** and find **Race goal**. Try “Protect position”, “Push for positions” and “Reset strategy”. Adaptive favors gains off the podium and requires more battery and space behind when defending a podium. Push still respects damage, caution and defensive limits. The selected goal stays until changed, including after a restart. “Quiet” suppresses automatic tactics and ordinary lap summaries. Direct questions, imminent planned stops and incident alerts remain available.
4. For live testing, exit the demo. On a clear straight compare the gap and ERS shown on **Race** with the game. Check that braking or sustained steering delays a new tactic. Record timing, unexpected silence and false positives. Live tactical calls start after lap one and are disabled in the demo.

### Test gap trends

Run the demo again with hands-free enabled. Around six seconds in, ask “Am I catching him?” before the safety car at nine seconds. In a live race, try “Is the car behind closing?” or “Am I pulling away?” on a straight. The Race screen shows recent changes even if the mic is off. Front gap closing means you gained. Rear gap closing means the other car gained.

The app keeps about six seconds of lap packets in memory. It compares median gaps in two one-second windows about five seconds apart. Changes below 0.15 seconds count as steady. A mid-window reversal of more than 0.10 seconds outside the endpoint range counts as fluctuating. These initial thresholds need testing on track. Changes describe recent timing only and cannot predict a pass or lap pace.

The interval needs a unique active rival on the same lap outside the pits. A missing gap, rival change or half-second sampling interruption clears that comparison. Lap and position changes, cautions, flashbacks and session resets restart both. A pending model choice falls back to current local rules if a trend used in the prompt disappears or reverses. The trend readout itself works without Apple Intelligence and adds no unsolicited speech.

### What makes the decision

Local rules read the game plan, gaps, estimated ERS, weather, wing damage and wear. These thresholds are initial heuristics. For example, a rear gap under 1.5 seconds with at least 55% wear or less than 60% ERS blocks a discretionary attack. Missing telemetry can trigger one clarification question. Only the pit-loss clarification accepts a spoken number. Check the HUD and ask again after the feed recovers.

On supported iOS 26+ devices with Apple’s on-device model available, **On-device AI** compares attack and hold when both are viable and the driver asks. Only a choice from the validated list can be spoken. The panel labels the source. The model has three seconds before the app falls back to local rules. A session change, new lap, hazard or incompatible telemetry invalidates pending advice. Unsent requests expire after seven seconds. The app does not call a cloud model or send race data to a speech provider.

Proactive tactics use local rules and require three seconds of stable evidence, a clear radio window and a 40-second cooldown. They do not depend on DRS availability or restricted rival values. “Should we pit?” checks the game plan against wear and possible traffic. Wing repair gains are unknown. This build supports a bounded set of race questions.

## iPhone

1. Open the repository on your Mac and select Apex.xcodeproj in Xcode. Select the blue Apex project, the Apex app target, then Signing & Capabilities. Choose your Apple Account team and change the bundle ID if Xcode says it is taken.
2. Connect and trust the iPhone. Enable Developer Mode if prompted. Select the connected iPhone as the run destination and press ⌘R. Keep Apex open, preferably on power. Use the phone speaker or pair headphones to the phone.
3. Tap the connection label on Race, then **36s demo**. Expect P6, a safety car at 9 seconds with “Box this lap for hards”, “Safety car coming in. Stay out.” at 13 because the stop wasn’t made, a planned pit reminder at 18, left wing damage at 24 and a penalty at 30. The demo uses simulated values. Open the connection page again and tap **Exit demo and connect game**. This resets the listener.
4. Set up the game as described below. Allow Local Network access if asked. Begin a Grand Prix. From the first moving lap check that the lap, position and all four tire percentages agree with the game. Lap speech starts on the next observed consecutive lap in an active race. There is no lap announcement during caution, rain replaces the pit reminder with tire calls, and practice is silent.
5. Enable **Hands-free race radio** before starting the demo or race. Grant microphone and speech permissions when prompted. Listening requires fresh session and lap data in a race or demo. Leave Apex open. Say “gap behind”, “tires”, “pit plan”, “battery”, “last lap”, “wing” or “status”. Leave a short pause after each question. The mic pauses during replies. In a noisy room enable **Require “Engineer” first** and say “Engineer, gap behind”.
6. Say “quiet” to skip routine lap updates and proactive tactics while retaining incident alerts, imminent planned stops and direct answers. “Normal radio” restores them. “Stop listening” disables the microphone even in noisy-room mode. Mute voice silences output only. Backgrounding disables hands-free. No audio is uploaded or recorded. Topic buttons remain available without speech permissions.

### Questions in your own words

Known phrases are answered at once. Anything else that sounds like a question goes to Apple's on-device language model, which only picks the topic, the car and whether you asked why (`QuestionReader.swift`). The answer itself always comes from live data (`RaceAnswers.swift`, `Strategy.swift`), so the model can't invent a number. It needs an iPhone with Apple Intelligence turned on. Without it, or after two seconds, word rules (`Questions.swift`) pick the topic instead. `questions.tsv` holds example questions. `QuestionTests.swift` checks the word rules against them and `tools/ReaderBench.swift` measures the model on a Mac.

Debug builds save the last four races in Files, under Apex, Test logs: what the microphone heard, what was said or held back, and a thinned recording for `replay.py`. They hold anything said near the phone, so release builds never make them. Nothing is uploaded.

### Hands-free build checks

Run the demo twice to check recognition across restarts. With TV sound on, verify that replies do not trigger new questions. Check “quiet”, a direct question and “normal radio”, then background the app to confirm the mic switches off. In a solo race, compare at least two minutes of listening with and without the prefix. Routine lap calls wait up to five seconds for light steering and braking, then expire. These thresholds need live calibration. Spoken replies and incident alerts bypass that delay. The app prefers an installed English male voice when available. Speech is local and limited to supported phrases.

## Mac without phone signing

In Terminal, type "cd " and drag the extracted Apex folder into Terminal. Press Return. With the Apple command line tools installed, run the following.

~~~sh
bash mac-radio.sh
~~~

Allow incoming local traffic if prompted. Choose the Mac address on the same network as the PS5. Listen through the Mac. Type g, t, p, e, l, w, s or o and press Return for gaps, tires, plan, energy, lap time, wing, status or overtake mode. Use q then Return to quit. Use "bash mac-radio.sh --mute" for text only. This path shares the phone decoder and call rules, with terminal inputs and macOS speech. No iPhone, signing or Python required for live use.

## Game setup

The steps are the same on PS5, Xbox and PC, though only PS5 has been tested. F1 25 → Settings → Telemetry Settings. Use the same home LAN, including wired Ethernet if desired.

| Setting | Value |
|---|---|
| UDP Telemetry | On |
| UDP Broadcast Mode | Off |
| UDP IP Address | Active receiver's IPv4 address, excluding port |
| UDP Port | 20777 |
| UDP Send Rate | 20 Hz |
| UDP Format | 2026 for the 2026 season. 2025 also works, without active aero or overtake mode |

If the app says Listening, start driving and check the address again. Avoid guest networks, VPNs and client isolation. Pick Restart after changing Wi-Fi. A growing incompatible count means packets are arriving but have an unsupported layout. A three-second gap clears stale data. If a red flag clears in game but the app still shows it, tap Restart. No router port forwarding is needed.

## Recording and diagnostics

On iPhone tap Record before driving and Save at the end. Look in Files → On My iPhone → Apex. Capture uses 64 KiB batches up to about 400 MB, roughly an hour. Leaving the foreground stops the receiver and saves. A crash can lose the last batch. Recordings contain game session data, including other cars. Keep them private. No microphone audio is saved. Restart before each replay and turn off PS5 telemetry while replaying.

~~~sh
python3 replay.py 192.168.1.42
python3 replay.py 192.168.1.42 race-example.bin
python3 replay.py 192.168.1.42 --2026
~~~

Substitute the phone IP and actual filename. Without a file this separate 16-second network check gives two calls at about 6 and 12 seconds. Add `--2026` to send the same check in format 2026. It is different from the built-in 36-second demo.

## Developer checks

- "python3 check.py" builds C unit tests, exercises the phone demo and replays a synthetic capture.
- "python3 integration.py" uses UDP localhost port 20777. Stop the receiver and any live sender first.
- "bash verify-mac.sh" runs the C, strategy, voice pack and command tests and requests an unsigned generic iOS build using full Xcode. Select Xcode under Settings → Locations → Command Line Tools if needed. The build does not install anything.

- After the Mac checks, run `DerivedData/StrategyTests --model` for an optional synthetic comparison on a supported Mac. It skips inference if the model is unavailable. Timing and choices can vary by hardware and model version.

The review fixes cover amended pit plans, safety-car handovers, overlapping alerts, stale player data, invalid timing values and idle UDP peers. A pending damage or penalty alert expires after seven seconds or when conditions invalidate it.

The iPhone target includes the radio, voice, strategy and dashboard sources plus Race.c. The Swift test executables run on the Mac. The remaining C files are standalone terminal programs. The app needs iOS 17 or later and has one package dependency, [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0), which runs the [Phonon](https://huggingface.co/gradium/phonon-31m-en) voice (Apache 2.0). `NaturalVoice.swift` holds the app's side, so another speech engine only has to adopt `LineRenderer`. Original 0.1 design notes are in PS5-MVP.md. This README supersedes their setup, feature and recording details.

## Interpretation and limits

The pit comparison uses current intervals and historical lap times. Recheck estimates against the HUD before acting. Best lap comes from the game's player history. Gap behind uses the next active classified car's reported gap. ERS percentage assumes a 4 MJ store for modern F1 and 2026 cars and is approximate. EA does not state the 2026 store size, so compare it with the game. Use the game display for authoritative values. Other formulas show MJ. Voice queries recognize a limited set of complete English phrases. No background listening or network AI. Nothing is uploaded unless a player signs in, and then only their settings and debriefs.

The previous iPhone build received live PS5 telemetry. Hands-free recognition, audio routing, thermal behavior and corner timing still need physical testing with this build. Record any mismatch with lap, screen reading and expected value.

[EA 2026 Season Pack telemetry specification](https://forums.ea.com/t5/s/tghpe58374/attachments/tghpe58374/f1-games-game-info-hub-en/61/10/Data%20Output%20from%20F1%2025%202026%20Season%20Pack%20(Season%208).pdf)

[EA F1 25 telemetry specification](https://forums.ea.com/t5/s/tghpe58374/attachments/tghpe58374/f1-games-game-info-hub-en/61/4/Data%20Output%20from%20F1%2025%20v3.pdf)
