#!/usr/bin/env python3
"""Create optional offline radio clips on macOS. Dry run unless --render is set."""
import argparse
import base64
import http.client
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

CLIPS = {
    "radio-check": "Radio check. Loud and clear.",
    "safety-car": "Safety car.",
    "virtual-safety-car": "Virtual safety car.",
    "safety-car-in": "Safety car coming in.",
    "virtual-safety-car-end": "Virtual safety car ending.",
    "red-flag": "Red flag.",
    "stop-this-lap": "Planned stop this lap.",
    "stop-next-lap": "Planned stop next lap.",
    "attack": "Use battery on the next straight.",
    "defend": "Keep battery for defense.",
    "recharge": "Save battery this lap.",
    "protect": "Protect the podium.",
    "hold": "Hold position for now.",
}
ROOT = Path(__file__).resolve().parent / "build"
MAX_BYTES = 1 << 20
RATES = {"google": 0.016, "elevenlabs": 0.04}  # Indicative USD per 1,000 characters.


def request_mp3(provider, voice, text):
    headers = {"Content-Type": "application/json"}
    if provider == "google":
        host = "texttospeech.googleapis.com"
        path = "/v1/text:synthesize"
        headers["Authorization"] = "Bearer " + os.environ["GOOGLE_ACCESS_TOKEN"]
        headers["x-goog-user-project"] = os.environ["GOOGLE_CLOUD_PROJECT"]
        payload = {"input": {"text": text}, "voice": {"languageCode": "en-GB", "name": voice},
                   "audioConfig": {"audioEncoding": "MP3"}}
    else:
        host = "api.elevenlabs.io"
        path = "/v1/text-to-speech/" + voice + "?output_format=mp3_44100_128"
        headers["xi-api-key"] = os.environ["ELEVENLABS_API_KEY"]
        payload = {"model_id": "eleven_flash_v2_5", "text": text}

    # Fixed hosts. No redirects or retries, as failed requests may still be billed.
    conn = http.client.HTTPSConnection(host, timeout=30)
    try:
        conn.request("POST", path, json.dumps(payload).encode(), headers)
        response = conn.getresponse()
        if response.status != 200:
            raise RuntimeError(f"{provider} returned HTTP {response.status}")
        body = response.read(2 * MAX_BYTES)
    finally:
        conn.close()
    if provider == "google":
        body = base64.b64decode(json.loads(body)["audioContent"], validate=True)
    return body


def validate(path):
    if path.is_symlink() or not path.is_file() or not 0 < path.stat().st_size <= MAX_BYTES:
        raise RuntimeError(f"Invalid file or size for {path.name}")
    info = subprocess.run(["/usr/bin/afinfo", str(path)], capture_output=True,
                          text=True, timeout=10, check=True).stdout
    duration = re.search(r"estimated duration:\s*([\d.]+)", info, re.I)
    if not re.search(r"file type id:\s*MPG3\b", info, re.I) or not duration or not 0 < float(duration[1]) <= 8:
        raise RuntimeError(f"Expected MP3 up to 8 seconds for {path.name}")


def save_clip(path, data):
    if not 0 < len(data) <= MAX_BYTES:
        raise RuntimeError("Empty or oversized response")
    # Validate before publishing. Never replace an existing recording.
    with tempfile.TemporaryDirectory(dir=path.parent) as temp:
        candidate = Path(temp) / path.name
        candidate.write_bytes(data)
        validate(candidate)
        os.link(candidate, path)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--provider", choices=RATES)
    parser.add_argument("--voice-id", help="ElevenLabs voice ID or UK Neural2 voice (default en-GB-Neural2-B)")
    parser.add_argument("--clip", action="append", choices=CLIPS, help="Limit to one line. Repeat for more.")
    parser.add_argument("--render", action="store_true", help="Contact the provider. Charges may apply.")
    args = parser.parse_args(argv)
    if (args.render or args.voice_id) and not args.provider:
        parser.error("Choose --provider google or --provider elevenlabs.")
    voice = args.voice_id
    if args.provider == "google":
        voice = voice or "en-GB-Neural2-B"
        if not re.fullmatch(r"en-GB-Neural2-[A-Z]", voice):
            parser.error("Choose an en-GB-Neural2 voice.")
    if args.provider == "elevenlabs" and (voice or args.render):
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", voice or ""):
            parser.error("Supply a valid ElevenLabs --voice-id.")

    output = ROOT / f"{args.provider}-{voice}" / "VoicePack" if voice else None
    pending = {}
    for name in dict.fromkeys(args.clip or CLIPS):
        if output and (output / (name + ".mp3")).exists():
            validate(output / (name + ".mp3"))
            print(f"Reusing {name}.mp3")
        else:
            pending[name] = CLIPS[name]
            print(f"{name}.mp3  {CLIPS[name]}")
    chars = sum(map(len, pending.values()))
    print(f"{len(pending)} new clips, {chars} characters. Estimates before plan adjustments:")
    for provider in ([args.provider] if args.provider else RATES):
        print(f"  {provider}: USD {chars * RATES[provider] / 1000:.6f}")
    if not args.render:
        print("Dry run. No network requests or output files.")
        return
    if pending:
        required = (["GOOGLE_ACCESS_TOKEN", "GOOGLE_CLOUD_PROJECT"] if args.provider == "google"
                    else ["ELEVENLABS_API_KEY"])
        for key in required:
            if not os.environ.get(key, "").strip():
                parser.error(f"Set {key} before rendering.")
        if not Path("/usr/bin/afinfo").exists():
            parser.error("Rendering requires macOS afinfo for local clip validation.")
        output.mkdir(parents=True, exist_ok=True)
        for name, text in pending.items():
            print(f"Rendering {name}.mp3", flush=True)
            save_clip(output / (name + ".mp3"), request_mp3(args.provider, voice, text))
    print(f"Copy this folder to Apex: {output}")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as error:
        sys.exit(str(error))
    except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError, http.client.HTTPException) as error:
        # Do not print request headers, credentials or provider response bodies.
        sys.exit(f"Stopped ({type(error).__name__}). Check the provider and local files before retrying.")
