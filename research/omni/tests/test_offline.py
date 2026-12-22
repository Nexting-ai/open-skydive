"""These tests run from the checkout without model dependencies or a GPU."""

import json
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path

from openskydive_omni.demo import replay
from openskydive_omni.media import Clip


def make_wav(path, rate=16000):
    with wave.open(str(path), "wb") as wav:
        wav.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        wav.writeframes(bytes(48000))


class OfflineChecks(unittest.TestCase):
    def test_replay(self):
        result = replay()
        self.assertEqual(result["draft_changes"], ["6", "7", "6", "7"])
        self.assertEqual(result["model_only_keys"], ["7", "7"])
        self.assertEqual(result["extra_keys_on_stop"], ["7"])
        self.assertNotIn("guard_replay_keys", result)
        self.assertNotIn("after_stop", result)

    def test_guard_is_a_separate_safety_regression(self):
        result = replay(include_guard=True)
        self.assertEqual(result["guard_replay_keys"], ["7"])
        self.assertEqual(result["after_stop"], "blocked")

    def test_cli_without_site_packages(self):
        out = subprocess.check_output(
            [sys.executable, "-S", "-B", "-m", "openskydive_omni", "demo"]
        )
        self.assertEqual(json.loads(out), replay())

    def test_clip(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "input.wav"
            make_wav(path)
            clip = Clip.read(path, "25,52")
            self.assertEqual(
                (clip.samples, len(clip.pcm), clip.frames), (24000, 64000, ("25", "52"))
            )
            self.assertEqual(Clip.read(path).frames, ("25", "25"))
            for names in ["", "42", "25,67,52", "../25"]:
                with self.assertRaises(ValueError):
                    Clip.read(path, names)
            path.write_bytes(path.read_bytes()[:-2])
            with self.assertRaises(ValueError):
                Clip.read(path)
            make_wav(path, 44100)
            with self.assertRaises(ValueError):
                Clip.read(path)
