# race-engineer
F1 Race engineer based of live telemetry during your races.

# Apex Radio 0.4.0 — hands-free test drive

Use one of the two paths below. The phone runs independently after installation. The Mac receiver is a standalone alternative if signing takes time. Choose one destination in the game.

## iPhone

1. Extract the ZIP on your Mac and open Apex.xcodeproj in Xcode. Select the blue Apex project, the Apex app target, then Signing & Capabilities. Choose your Apple Account team and change the bundle ID if Xcode says it is taken.
2. Connect and trust the iPhone. Enable Developer Mode if prompted. Select the connected iPhone as the run destination and press ⌘R. Keep Apex open, preferably on power. Use the phone speaker or pair headphones to the phone.
3. Tap Test voice, then Run 36-second demo. Expect P6, a safety car at 9 seconds, its return at 13, a planned pit reminder at 18, left wing damage at 24 and a penalty at 30. The demo uses simulated values. Tap Exit demo and connect PS5. This resets the listener.
4. Set up the PS5 as described below. Allow Local Network access if asked. Begin a Grand Prix. From the first moving lap check that speed, lap and all four tire percentages agree with the game. Lap speech starts on the next observed consecutive lap in an active race. There is no lap announcement during caution, rain does not trigger a pit reminder, and practice is silent.
5. Enable **Hands-free race radio** before starting the demo or race. Grant microphone and speech permissions when prompted. Listening requires fresh session and lap data in a race or demo. Leave Apex open. Say “gap behind”, “tires”, “pit plan”, “battery”, “last lap”, “wing” or “status”. Leave a short pause after each question. The mic pauses during replies. In a noisy room enable **Require “Engineer” first** and say “Engineer, gap behind”.
6. Say “quiet” to skip routine lap updates while retaining incident alerts, imminent planned stops and direct answers. “Normal radio” restores them. “Stop listening” disables the microphone even in noisy-room mode. Mute voice silences output only. Backgrounding disables hands-free. No audio is uploaded or recorded. Topic buttons remain available without speech permissions.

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
- "bash verify-mac.sh" runs the checks in check.py and requests an unsigned generic iOS build using full Xcode. Select Xcode under Settings → Locations → Command Line Tools if needed. The build does not install anything.

The review fixes cover amended pit plans, safety-car handovers, overlapping alerts, stale player data, invalid timing values and idle UDP peers. A pending damage or penalty alert expires after seven seconds or when conditions invalidate it.

The Xcode target includes the three Swift files and Race.c. The remaining C files are standalone terminal programs. The project has no package dependencies. Original 0.1 design notes are in PS5-MVP.md. This README supersedes their setup, feature and recording details.

## Interpretation and limits

Pit calls repeat the game's proposed lap and projected position when available. They do not simulate rivals or give a box/stay-out decision. Best lap comes from the game's player history. Gap behind uses the next active classified car's reported gap. ERS percentage assumes a 4 MJ store for modern F1 and is approximate. Use the game display for authoritative values. Other formulas show MJ. Voice queries recognize a limited set of complete English phrases. No background listening, network AI or cloud uploads.

The previous iPhone build received live PS5 telemetry. Hands-free recognition, audio routing, thermal behavior and corner timing still need physical testing with this build. Record any mismatch with lap, screen reading and expected value.

[EA F1 25 telemetry specification](https://forums.ea.com/t5/s/tghpe58374/attachments/tghpe58374/f1-games-game-info-hub-en/61/4/Data%20Output%20from%20F1%2025%20v3.pdf)
