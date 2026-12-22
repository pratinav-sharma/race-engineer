# Apex Radio 0.5.1 — strategy and voice test drive

Use one of the two paths below. The phone runs independently after installation. The Mac receiver is a standalone alternative if signing takes time. Choose one destination in the game.

## Test the new iPhone features

1. Open **Engineer voice**. Choose an installed male English voice and press **Radio check** with mute off. Automatic prefers British English. Enhanced and Premium appear only when installed. For optional pre-rendered ElevenLabs or Google Neural2 calls see the [offline voice pack guide](voicepacks/README.md). No provider audio or credentials are bundled.
2. Enable **Hands-free race radio**, grant the two permissions and start the **36-second demo**. In the first eight seconds say “Should I push?” or tap **Advise me**. The simulated car is P6, inside a second of the car ahead. Ask “Why?” before the safety car appears at nine seconds. The explanation comes from the supporting telemetry for the last valid call.
3. Expand **Race goal**. Try “Protect position”, “Push for positions” and “Reset strategy”. Adaptive favors gains off the podium and requires more battery and space behind when defending a podium. Push still respects damage, caution and defensive limits. The selected goal stays until changed or the app restarts. “Quiet” suppresses automatic tactics and ordinary lap summaries. Direct questions, imminent planned stops and incident alerts remain available.
4. For live testing, exit the demo. On a clear straight compare the gap and ERS shown in **Race Strategy** with the game. Check that braking or sustained steering delays a new tactic. Record timing, unexpected silence and false positives. Live tactical calls start after lap one and are disabled in the demo.

### Test gap trends

Run the demo again with hands-free enabled. Around six seconds in, ask “Am I catching him?” before the safety car at nine seconds. In a live race, try “Is the car behind closing?” or “Am I pulling away?” on a straight. The Race Strategy panel shows recent changes even if the mic is off. Front gap closing means you gained. Rear gap closing means the other car gained.

The app keeps about six seconds of lap packets in memory. It compares median gaps in two one-second windows about five seconds apart. Changes below 0.15 seconds count as steady. A mid-window reversal of more than 0.10 seconds outside the endpoint range counts as fluctuating. These initial thresholds need testing on track. Changes describe recent timing only and cannot predict a pass or lap pace.

The interval needs a unique active rival on the same lap outside the pits. A missing gap, rival change or half-second sampling interruption clears that comparison. Lap and position changes, cautions, flashbacks and session resets restart both. A pending model choice falls back to current local rules if a trend used in the prompt disappears or reverses. The trend readout itself works without Apple Intelligence and adds no unsolicited speech.

### What makes the decision

Local rules read the game plan, gaps, estimated ERS, weather, wing damage and wear. These thresholds are initial heuristics. For example, a rear gap under 1.5 seconds with at least 55% wear or less than 60% ERS blocks a discretionary attack. Missing telemetry can trigger one clarification question. Numeric answers to clarifications are not ingested yet. Check the HUD and ask again after the feed recovers.

On supported iOS 26+ devices with Apple’s on-device model available, **On-device AI** compares attack and hold when both are viable and the driver asks. Only a choice from the validated list can be spoken. The panel labels the source. The model has three seconds before the app falls back to local rules. A session change, new lap, hazard or incompatible telemetry invalidates pending advice. Unsent requests expire after seven seconds. The app does not call a cloud model or send race data to a speech provider.

Proactive tactics use local rules and require three seconds of stable evidence, a clear radio window and a 40-second cooldown. They do not depend on DRS availability or restricted rival values. “Should we pit?” reports the game's plan. Wear and wing questions cannot forecast stint life or repair gains. This build supports a bounded set of race questions.

## iPhone

1. Open the repository on your Mac and select Apex.xcodeproj in Xcode. Select the blue Apex project, the Apex app target, then Signing & Capabilities. Choose your Apple Account team and change the bundle ID if Xcode says it is taken.
2. Connect and trust the iPhone. Enable Developer Mode if prompted. Select the connected iPhone as the run destination and press ⌘R. Keep Apex open, preferably on power. Use the phone speaker or pair headphones to the phone.
3. Tap Test voice, then Run 36-second demo. Expect P6, a safety car at 9 seconds, its return at 13, a planned pit reminder at 18, left wing damage at 24 and a penalty at 30. The demo uses simulated values. Tap Exit demo and connect PS5. This resets the listener.
4. Set up the PS5 as described below. Allow Local Network access if asked. Begin a Grand Prix. From the first moving lap check that speed, lap and all four tire percentages agree with the game. Lap speech starts on the next observed consecutive lap in an active race. There is no lap announcement during caution, rain does not trigger a pit reminder, and practice is silent.
5. Enable **Hands-free race radio** before starting the demo or race. Grant microphone and speech permissions when prompted. Listening requires fresh session and lap data in a race or demo. Leave Apex open. Say “gap behind”, “tires”, “pit plan”, “battery”, “last lap”, “wing” or “status”. Leave a short pause after each question. The mic pauses during replies. In a noisy room enable **Require “Engineer” first** and say “Engineer, gap behind”.
6. Say “quiet” to skip routine lap updates and proactive tactics while retaining incident alerts, imminent planned stops and direct answers. “Normal radio” restores them. “Stop listening” disables the microphone even in noisy-room mode. Mute voice silences output only. Backgrounding disables hands-free. No audio is uploaded or recorded. Topic buttons remain available without speech permissions.

### Hands-free build checks

Run the demo twice to check recognition across restarts. With TV sound on, verify that replies do not trigger new questions. Check “quiet”, a direct question and “normal radio”, then background the app to confirm the mic switches off. In a solo race, compare at least two minutes of listening with and without the prefix. Routine lap calls wait up to five seconds for light steering and braking, then expire. These thresholds need live calibration. Spoken replies and incident alerts bypass that delay. The app prefers an installed English male voice when available. Speech is local and limited to supported phrases.

## Mac without phone signing

In Terminal, type "cd " and drag the extracted Apex folder into Terminal. Press Return. With the Apple command line tools installed, run the following.

~~~sh
bash mac-radio.sh
~~~

Allow incoming local traffic if prompted. Choose the Mac address on the same network as the PS5. Listen through the Mac. Type g, t, p, e, l, w or s and press Return for gaps, tires, plan, energy, lap time, wing or status. Use q then Return to quit. Use "bash mac-radio.sh --mute" for text only. This path shares the phone decoder and call rules, with terminal inputs and macOS speech. No iPhone, signing or Python required for live use.

## PS5

F1 25 → Settings → Telemetry Settings. Use the same home LAN, including wired Ethernet if desired.

| Setting | Value |
|---|---|
| UDP Telemetry | On |
| UDP Broadcast Mode | Off |
| UDP IP Address | Active receiver's IPv4 address, excluding port |
| UDP Port | 20777 |
| UDP Send Rate | 20 Hz |
| UDP Format | 2025 |

If the app says Listening, start driving and check the address again. Avoid guest networks, VPNs and client isolation. Pick Restart after changing Wi-Fi. A growing incompatible count means packets are arriving but have an unsupported layout. A three-second gap clears stale data. If a red flag clears in game but the app still shows it, tap Restart. No router port forwarding is needed.

## Recording and diagnostics

On iPhone tap Record before driving and Save at the end. Look in Files → On My iPhone → Apex. Capture uses 64 KiB batches up to about 256 MB. Leaving the foreground stops the receiver and saves. A crash can lose the last batch. Recordings contain game session data, including other cars. Keep them private. No microphone audio is saved. Restart before each replay and turn off PS5 telemetry while replaying.

~~~sh
python3 replay.py 192.168.1.42
python3 replay.py 192.168.1.42 race-example.bin
~~~

Substitute the phone IP and actual filename. Without a file this separate 16-second network check gives two calls at about 6 and 12 seconds. It is different from the built-in 36-second demo.

## Developer checks

- "python3 check.py" builds C unit tests, exercises the phone demo and replays a synthetic capture.
- "python3 integration.py" uses UDP localhost port 20777. Stop the receiver and any live sender first.
- "bash verify-mac.sh" runs the C, strategy, voice pack and command tests and requests an unsigned generic iOS build using full Xcode. Select Xcode under Settings → Locations → Command Line Tools if needed. The build does not install anything.

- After the Mac checks, run `DerivedData/StrategyTests --model` for an optional synthetic comparison on a supported Mac. It skips inference if the model is unavailable. Timing and choices can vary by hardware and model version.

The review fixes cover amended pit plans, safety-car handovers, overlapping alerts, stale player data, invalid timing values and idle UDP peers. A pending damage or penalty alert expires after seven seconds or when conditions invalidate it.

The iPhone target includes the radio, voice, strategy and dashboard sources plus Race.c. The Swift test executables run on the Mac. The remaining C files are standalone terminal programs. The project has no package dependencies. Original 0.1 design notes are in PS5-MVP.md. This README supersedes their setup, feature and recording details.

## Interpretation and limits

Pit calls repeat the game's proposed lap and projected position when available. They do not simulate rivals or give a box/stay-out decision. Best lap comes from the game's player history. Gap behind uses the next active classified car's reported gap. ERS percentage assumes a 4 MJ store for modern F1 and is approximate. Use the game display for authoritative values. Other formulas show MJ. Voice queries recognize a limited set of complete English phrases. No background listening, network AI or cloud uploads.

The previous iPhone build received live PS5 telemetry. Hands-free recognition, audio routing, thermal behavior and corner timing still need physical testing with this build. Record any mismatch with lap, screen reading and expected value.

[EA F1 25 telemetry specification](https://forums.ea.com/t5/s/tghpe58374/attachments/tghpe58374/f1-games-game-info-hub-en/61/4/Data%20Output%20from%20F1%2025%20v3.pdf)
