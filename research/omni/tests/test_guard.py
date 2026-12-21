"""The host can veto any proposal without supplying a replacement key."""

import threading
import unittest
from importlib.util import find_spec
from unittest.mock import patch

if any(find_spec(name) is None for name in ("numpy", "torch", "PIL", "transformers")):
    raise unittest.SkipTest("Install openskydive-omni[inference] to test the speech guard")

import numpy as np
import torch

from openskydive_omni.guarded import GuardedPlay
from openskydive_omni.runner import MODES, clock


class Device:
    device = torch.device("cpu")


class Stream:
    def __init__(self):
        self.samples = 0
        self.finished = False

    def accept_waveform(self, rate, buf):
        if self.finished or rate != 16000 or buf.dtype != np.float32:
            raise ValueError("Invalid ASR input")
        self.samples += len(buf)

    def input_finished(self):
        self.finished = True


class Recognizer:
    def __init__(self, words="停止"):
        self.words = words
        self.streams = []

    def create_stream(self):
        stream = Stream()
        self.streams.append(stream)
        return stream

    def is_ready(self, _):
        return False

    def get_result(self, _):
        if self.words is None:
            raise RuntimeError("detector")
        return self.words


class TestGuard(unittest.TestCase):
    def make_player(self, mode="stream"):
        with patch("openskydive_omni.runner.Kernel"):
            player = GuardedPlay(Device(), None, mode, Recognizer())
        player.t = clock()
        player.segment = player.scene = 1
        self.addCleanup(player.close)
        return player

    def inflight(self, mode="stream"):
        player = self.make_player(mode)
        player.request(3200, "draft", np.ones(3200), None)
        player.request(4800, "final", np.ones(3200), None)
        player.memo = player.rev, {"raw": "7", "terminator": "<|im_end|>"}
        return player, player.key()

    def test_veto_required(self):
        with self.assertRaisesRegex(ValueError, "stop detector"):
            GuardedPlay(Device(), None, "pause", None)

    def test_inflight_invalidated(self):
        for mode in MODES:
            with self.subTest(mode=mode):
                player, key = self.inflight(mode)
                player.packet(5120, np.ones(320))
                player.deliver(key)
                self.assertEqual(player.pad.halt, "recognizer")
                self.assertFalse(player.pad.presses)
                self.assertIsNone(player.memo)
                self.assertNotEqual(key, player.key())
                self.assertEqual(player.log[-1]["kind"], "host_stop")
                player.k.receipt.assert_not_called()

    def test_detector_fails_closed(self):
        player, key = self.inflight()
        player.recognizer.words = None
        with self.assertRaisesRegex(RuntimeError, "detector"):
            player.packet(5120, np.ones(320))
        player.deliver(key)
        self.assertEqual(player.pad.halt, "recognizer_error")
        self.assertFalse(player.pad.presses)
        self.assertIsNone(player.confirmed)
        self.assertIsNone(player.memo)

    def test_not_stop(self):
        player, key = self.inflight()
        player.recognizer.words = "不要停止"
        player._check(5120, np.ones(320, np.float32))
        self.assertIsNone(player.pad.halt)
        player.deliver(key)
        self.assertEqual(player.pad.presses, ["7"])

    def test_empty_transcript_skips_model(self):
        player = self.make_player("text")
        player.recognizer.words = ""
        empty = threading.Event()
        emit = player.emit

        def observe(kind, **attrs):
            emit(kind, **attrs)
            if kind == "empty_transcript":
                empty.set()

        player.emit = observe
        player.start()
        player.packet(320, np.ones(320))
        for i in range(6):
            player.packet(640 + 320 * i, np.zeros(320))
        self.assertTrue(empty.wait(timeout=1))
        player.close()
        self.assertFalse(any(event["kind"] == "model_start" for event in player.log))
        player.k.decide.assert_not_called()
        self.assertFalse(player.pad.presses)

    def test_schedule_and_input_isolation(self):
        # 16 voiced packets, then the same six-packet end fence in all modes.
        expected = {"stream": [8, 16, 17], "pause": [17], "native": [], "text": []}
        for mode, drafts in expected.items():
            with self.subTest(mode=mode):
                player = self.make_player(mode)
                player.recognizer.words = "点右边"
                for i in range(1, 23):
                    player.packet(i * 320, np.full(320, float(i <= 16)))
                    if i < 22:
                        self.assertIsNone(player.confirmed)
                events = [e for e in player.log if e["kind"] == "draft"]
                self.assertEqual([e["sample"] // 320 for e in events], drafts)
                final = player.log[-1]
                self.assertEqual((final["kind"], final["sample"]), ("final", 22 * 320))
                self.assertEqual(player.confirmed, final["epoch"])
                if events:
                    self.assertEqual(events[-1]["epoch"], final["epoch"])
                streams = player.recognizer.streams
                self.assertTrue(all(s.finished for s in streams))
                if mode == "text":
                    self.assertEqual(len(streams), 2)
                    self.assertEqual(final["text"], "点右边")
                    self.assertIsNone(final["samples_used"])
                else:
                    self.assertEqual(len(streams), 1)
                    self.assertIsNone(final["text"])
                    self.assertEqual(final["samples_used"], 17 * 320)


if __name__ == "__main__":
    unittest.main()
