"""Offline tests. No credentials, speaker, network, or user files required."""
import base64
import contextlib
import io
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import render

# Synthetic silent MPEG-1 Layer III frames at 128 kbps, 44.1 kHz.
SILENCE = (bytes.fromhex("fffb90c0") + bytes(413)) * 37


class PackTests(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.root = Path(stack.enter_context(tempfile.TemporaryDirectory(dir=Path(__file__).parent))) / "build"
        stack.enter_context(patch.object(render, "ROOT", self.root))
        self.client = stack.enter_context(patch("http.client.HTTPSConnection"))
        self.conn = self.client.return_value
        self.response = self.conn.getresponse.return_value
        self.response.status = 200
        self.response.read.return_value = SILENCE
        stack.enter_context(patch.dict("os.environ", {
            "GOOGLE_ACCESS_TOKEN": "fake", "GOOGLE_CLOUD_PROJECT": "test-project",
            "ELEVENLABS_API_KEY": "fake",
        }))
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        stack.enter_context(contextlib.redirect_stderr(io.StringIO()))

    def test_matches_iphone(self):
        swift = (Path(__file__).resolve().parents[1] / "Voice.swift").read_text()
        clips = re.findall(r'^\s*"([^"]+)":\s*"([a-z-]+)"', swift, re.M)
        self.assertEqual({name: phrase for phrase, name in clips}, render.CLIPS)

    def test_dry_run_and_guardrails(self):
        render.main([])
        render.main(["--provider", "google"])
        for args in [[], ["--provider", "elevenlabs", "--voice-id", "../bad"]]:
            with self.assertRaises(SystemExit):
                render.main(args + ["--render"])
        with patch.dict("os.environ", {}, clear=True), self.assertRaises(SystemExit):
            render.main(["--provider", "google", "--render"])
        self.client.assert_not_called()
        self.assertFalse(self.root.exists())

    @unittest.skipUnless(Path("/usr/bin/afinfo").exists(), "macOS validation")
    def test_google_and_reuse(self):
        self.response.read.return_value = json.dumps({"audioContent": base64.b64encode(SILENCE).decode()}).encode()
        args = ["--provider", "google", "--clip", "radio-check", "--render"]
        render.main(args)
        render.main(args)
        self.client.assert_called_once_with("texttospeech.googleapis.com", timeout=30)
        method, path, body, headers = self.conn.request.call_args.args
        self.assertEqual((method, path), ("POST", "/v1/text:synthesize"))
        self.assertEqual(headers["Authorization"], "Bearer fake")
        self.assertEqual(json.loads(body)["voice"]["name"], "en-GB-Neural2-B")
        self.assertEqual(next(self.root.rglob("radio-check.mp3")).read_bytes(), SILENCE)

    @unittest.skipUnless(Path("/usr/bin/afinfo").exists(), "macOS validation")
    def test_elevenlabs(self):
        render.main(["--provider", "elevenlabs", "--voice-id", "sample", "--render"])
        self.assertEqual(len(list(self.root.rglob("*.mp3"))), len(render.CLIPS))
        method, path, body, headers = self.conn.request.call_args.args
        self.assertEqual(path, "/v1/text-to-speech/sample?output_format=mp3_44100_128")
        self.assertEqual(json.loads(body)["model_id"], "eleven_flash_v2_5")
        self.assertEqual(headers["xi-api-key"], "fake")

    def test_http_error_stops_without_retry(self):
        self.response.status = 429
        with self.assertRaisesRegex(RuntimeError, "429"):
            render.main(["--provider", "google", "--render"])
        self.conn.request.assert_called_once()
        self.assertFalse(list(self.root.rglob("*.mp3")))

    @unittest.skipUnless(Path("/usr/bin/afinfo").exists(), "macOS validation")
    def test_invalid_audio_is_never_published(self):
        for data in (b"", b"invalid", SILENCE * 10, bytes(render.MAX_BYTES + 1)):
            self.response.read.return_value = data
            with self.assertRaises((RuntimeError, subprocess.CalledProcessError)):
                render.main(["--provider", "elevenlabs", "--voice-id", "sample", "--render"])
            self.assertFalse(list(self.root.rglob("*.mp3")))


if __name__ == "__main__":
    unittest.main()
