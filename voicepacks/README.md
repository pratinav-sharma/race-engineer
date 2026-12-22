# Optional offline voice packs

Apex can play 13 fixed English calls from MP3 files on the iPhone. Live numbers and other replies use the selected iPhone voice. The iPhone needs no provider key or cloud voice connection. The Mac generator sends only fixed lines from `render.py` to one provider when you explicitly request rendering. Never paste keys into source files, command arguments, or chat.

## Start offline

From the repository root on a Mac with Python 3.8 or newer, run these commands. No Python packages are required.

```sh
python3 voicepacks/render.py
python3 -B voicepacks/test_render.py
```

The first command lists the calls and estimates the generation cost. The second tests provider formats with fake HTTP responses, checks the filenames against the Swift app, and validates synthetic silent MP3s using macOS `afinfo`.

The full set has 279 characters including spaces and punctuation. These figures estimate a single generation of the pack in USD. Replaying MP3s locally involves no provider requests.

| Option | Published rate used | Estimated pack |
| --- | ---: | ---: |
| [Google Cloud Neural2](https://cloud.google.com/text-to-speech/pricing) | $16 per million characters | $0.004464 |
| [ElevenLabs Flash](https://elevenlabs.io/pricing/api) | $0.04 per thousand characters | $0.011160 |

Check current rates, minimums, credits, and your voice's terms before rendering. Your bill can differ. Use voices you have permission to use. Keep test packs private and confirm rights for commercial use, attribution and redistribution before sharing any audio or shipping it in an app.

## Render a single audition

**The following commands can incur charges.** Choose one provider. These examples use macOS zsh. Listen to the radio check before generating more clips. Remove `--clip radio-check` to generate every missing line. Omit `--render` to preview the plan offline.

### Google Cloud

Enable Cloud Text-to-Speech in your billing project and sign in to the Google Cloud CLI. See the [REST setup](https://cloud.google.com/text-to-speech/docs/create-audio) and [voice list](https://cloud.google.com/text-to-speech/docs/voices). The default is a male UK English voice. Pass `--voice-id en-GB-Neural2-D` for another option.

```sh
GOOGLE_CLOUD_PROJECT='YOUR_PROJECT_ID' GOOGLE_ACCESS_TOKEN="$(gcloud auth print-access-token)" \
  python3 voicepacks/render.py --provider google --clip radio-check --render
```

### ElevenLabs

Use an authorized [voice ID](https://elevenlabs.io/docs/api-reference/text-to-speech/convert) and a key with text-to-speech access. The script selects [Flash v2.5](https://elevenlabs.io/docs/overview/models). This zsh example prompts for the key without echoing it and removes it when the subshell exits.

```sh
(
  read -rs 'ELEVENLABS_API_KEY?ElevenLabs key: '
  echo
  export ELEVENLABS_API_KEY
  python3 voicepacks/render.py --provider elevenlabs --voice-id YOUR_VOICE_ID --clip radio-check --render
)
```

## Install on the iPhone

1. The command prints a folder under `voicepacks/build/<provider>-<voice>/VoicePack`. On the Mac, preview `radio-check.mp3` in Finder. Listen for clipped words, volume jumps, or awkward pacing.
2. Launch Apex once. Transfer the MP3s to Files, then move them into **On My iPhone → Apex → VoicePack**. Keep the filenames unchanged and avoid a nested VoicePack folder. When switching providers, move the old pack aside first to avoid mixing voices.
3. In Apex, open **Engineer voice**, enable **Use offline voice pack**, tap **Refresh voices**, then **Radio check**. Compare with the same check with the pack disabled. Rehearse in the demo before racing.

Only MP3s up to eight seconds and one MiB each are accepted. Output stays out of Git. The tool never overwrites existing clips. It reuses valid files for the same provider and voice, including after partial failures. If you need to regenerate a line, move its file out of the output folder first. Check usage on the provider side before retrying a failed request.
