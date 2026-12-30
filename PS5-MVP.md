# Apex Radio · PS5 race engineer
**Technical specification and test plan | 18 December 2026 | Build 0.1**

Today's finish line is one F1 25 Grand Prix on a physical iPhone. The driver hears position and worst tire wear once per lap, plus a reminder when the game's planned stop approaches. The phone stays open and unlocked on a charger. Use its speaker or headphones paired to the phone. The Mac can disconnect after installation.

## Build order for today

Time boxes start once a compatible Xcode and iOS device support are installed. These are estimates for validating and fixing the supplied source. Reserve extra time for signing, downloads or device issues.

| Elapsed | Work | Exit test |
|---|---|---|
| 0–30 min | Open Apex.xcodeproj on Mac. Select Apex target → Signing & Capabilities, choose Personal Team and a unique bundle ID. Connect and trust iPhone, enable Developer Mode when prompted, select phone and Run. | The phone displays its IPv4 address. Test voice plays. |
| 30–50 min | From the extracted folder run the synthetic sender below. Stop PS5 telemetry first. | P6 and varying speed appear. Two calls arrive. Signal loss clears the dashboard. |
| 50–80 min | Connect PS5 and run three laps with Record enabled. | Speed, P number, lap and worst tire agree with the game. Save the capture. |
| 80–110 min | Turn UDP off and back on, background and reopen the app, then replay the saved run. | Data recovers without old calls. Replay reproduces observed lap changes. |
| 110–180 min | Run a dry Grand Prix long enough to have a scheduled stop. Compare with strategy screen. | Reminder matches the plan or is withheld when unavailable. Log mismatches before inviting testers. |

**If time runs short**, prioritize a live lap call on the PS5. Disable pit speech if the game and app disagree. A speed display alone proves connectivity. A synthetic run alone does not establish hardware compatibility.

## Device setup

Use a home network where clients can reach each other. In F1 25 → Settings → Telemetry Settings, turn UDP on and broadcast off. Enter the phone's Wi-Fi IPv4 address from Apex. Set port 20777, rate 20 Hz and format **2025**. Start driving. Restart the listener after a Wi-Fi change. Use a single sender at a time. No router port forwarding, console login, backend or API key is needed.

If there is no signal, check the current phone IP, guest-network isolation, VPN, port conflicts and selected format. Test with the Mac sender to separate game setup from receiver issues. If the voice is silent, check mute, media volume and the iPhone audio route. A PS5 headset does not automatically receive iPhone audio.

## Implementation contract

Apex.swift owns the foreground UDP listener, display, speech and local capture. Network.framework delivers datagrams on the main queue. The receiver retains each connection, reads again after each message and redraws at 5 Hz. Race.c holds the portable decoder and rules. Race.h bridges it to Swift. Test code is excluded from the app target.

Packed little-endian bytes, zero-based offsets. Require at least 29 bytes, format 2025 at 0, version 1 at 5 and player index below 22 at 27. Identify packets by byte 6. Reset on session UID change at 7. Reject duplicate or older overall frames at 23 separately for each type. For car records use base 29 + player index × stride.

| Packet | Bytes | Fields read |
|---|---:|---|
| 1 · Session | 753 | Absolute weather 29, forecast count 155 and 8-byte samples from 156, laps 32, type 35, pause 43, spectator 44, safety 153, ideal/latest/rejoin 682–684 |
| 2 · Lap | 1285 | Stride 57. Ahead gap milliseconds +14 and minutes +16, position +32, lap +33, pit +34, stops +35, result +45 |
| 6 · Car telemetry | 1352 | Stride 60. Speed in km/h at +0 |
| 10 · Damage | 1041 | Stride 46. Four float percentages at +0/4/8/12, rear left, rear right, front left, front right |

### Radio policy

- Start quietly. Speak only on a consecutive lap increment with fresh race and lap data, active driver, valid position and no pit, pause or spectating. Deduplicate by highest announced lap. A backward lap cancels speech. Same-lap flashbacks have no dedicated event handling.
- Use the highest valid tire wear value. Omit expired data after three seconds. Missing wear never becomes zero wear. Do not queue messages while the voice is busy.
- Use EA's ideal pit lap only. At one lap before, announce the upcoming stop. On that lap include rejoin P1–22 if provided. Suppress the reminder in rain, under safety car, VSC or formation, on invalid or past targets and during a stop. Require a changed future target after stopping. Latest lap is decoded for diagnostics. No independent pit optimization.
- Each feed expires separately. Losing all inputs clears the display and cancels speech. Backgrounding closes the listener and saves an active recording. Foregrounding restarts it.

## Reproducible checks

Run from the extracted Apex directory with Python 3.8+ and the Xcode command line tools. Substitute the phone's actual address. Tap Restart before each replay to clear frame counters. Do not replay into a live session.

```sh
cc -std=c17 -Wall -Wextra -Werror Race.c test.c -o /tmp/apex-test
/tmp/apex-test
python3 replay.py 192.168.1.42
```

The 16-second demo begins on lap 1. Expect P6, a 1.450 s gap, front left 42%, then calls around 6 and 12 seconds for laps 2 and 3. The second call should include predicted rejoin P12. The dashboard should clear about three seconds after the stream ends.

Tap Record, drive, then Save. Transfer the file from Files → On My iPhone → Apex to the Mac and run `python3 replay.py 192.168.1.42 race-example.bin` with its actual filename. Records contain elapsed milliseconds (uint32 LE), payload size (uint16 LE), then an accepted UDP packet. The app buffers up to roughly 24 MB and automatically saves at the cap. A crash before save loses buffered data. Captures can contain other cars' race data. Keep them private and delete them from Files when no longer needed.

## Validation status and limits

Linux checks passed for C logic with synthetic data, including invalid lengths and player index, session reset, duplicate frames, lap rollback, stale input, pit changes, caution and rain. The Python demo was serialized, replayed and passed through the C decoder with exactly two call events. No Apple SDK, iPhone or PS5 was connected for validation. Xcode compilation, signing, actual UDP delivery, voice timing, replay from Files and real race accuracy remain open.

Defer two-way voice, custom tire models, rival strategy, cloud storage, accounts, subscriptions, TestFlight and additional platforms until the live gate passes.

## References

- [EA F1 25 UDP format v3](https://forums.ea.com/t5/s/tghpe58374/attachments/tghpe58374/f1-games-game-info-hub-en/61/4/Data%20Output%20from%20F1%2025%20v3.pdf)
- [Apple networking API selection](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api)
- [Apple device deployment](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)
