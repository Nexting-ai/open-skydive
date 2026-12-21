"""Deterministic timing and race tests. No accounts, media fixtures or devices."""

import tempfile
import threading
import unittest
import wave
from importlib.util import find_spec
from pathlib import Path
from unittest.mock import patch

if any(find_spec(name) is None for name in ("numpy", "torch", "PIL", "transformers")):
    raise unittest.SkipTest("Install openskydive-omni[inference] to run scheduler tests")

import numpy as np
import torch
from PIL import Image

from openskydive_omni.runner import Play, clock


class Device:
    device = torch.device("cpu")


def response(key="7"):
    return {"raw": key, "terminator": "<|im_end|>"}


class Sink:
    def __init__(self, *_):
        self.log = []
        self.started = threading.Event()
        self.release = threading.Event()

    def receipt(self, key):
        self.log.append(key)
        self.started.set()
        if not self.release.wait(timeout=2):
            raise TimeoutError("Test did not release receipt")


class Race(unittest.TestCase):
    def setUp(self):
        with patch("openskydive_omni.runner.Kernel", Sink):
            self.player = Play(Device(), None, "stream")
        self.player.t = clock()
        self.player.segment = self.player.scene = 1
        self.addCleanup(self.player.close)
        self.addCleanup(self.player.k.release.set)

    def prepare(self, key="7"):
        player = self.player
        player.request(3200, "draft", np.ones(3200), None)
        player.memo = (player.rev, response(key))
        player.request(4800, "final", np.ones(3200), None)
        return player.key()

    def test_frame(self):
        old = self.prepare()
        self.player.picture(16000, Path("replacement.png"))
        self.player.deliver(old)
        self.assertFalse(self.player.pad.presses)

    def test_deadline(self):
        old = self.prepare()
        self.player.next_tick = 0
        self.player.deliver(old)
        self.assertFalse(self.player.pad.presses)
        self.assertEqual(self.player.log[-1]["kind"], "await_input")

    def test_quiet_resume(self):
        player = self.player
        for mode in ("pause", "stream"):
            with self.subTest(mode=mode):
                player.mode = mode
                for i in range(4):
                    player.packet((i + 1) * 320, np.ones(320))
                player.packet(1600, np.zeros(320))
                old = player.key()
                player.memo = (player.rev, response("6"))
                player.packet(1920, np.ones(320))
                self.assertNotEqual(old, player.key())
                self.assertIsNone(player.confirmed)
                self.assertIsNone(player.memo)
                for i in range(6):
                    player.packet(2240 + i * 320, np.zeros(320))
                self.assertEqual(player.confirmed, player.rev)
                player.deliver(old)
                self.assertFalse(player.pad.presses)

    def test_expired_before_final(self):
        player = self.player
        for mode in ("pause", "stream"):
            with self.subTest(mode=mode):
                player.mode = mode
                for i in range(3):
                    player.packet((i + 1) * 320, np.ones(320))
                player.packet(1280, np.zeros(320))
                player.picture(16000, Path("another.png"))
                for i in range(5):
                    player.packet(16320 + i * 320, np.zeros(320))
                self.assertIsNone(player.confirmed)
                self.assertEqual(player.log[-1]["kind"], "expired_audio")

    def test_no_post_stop(self):
        self.player.deliver(self.prepare("X"))
        self.assertEqual(self.player.pad.halt, "model")
        self.player.deliver(self.prepare())
        self.assertFalse(self.player.pad.presses)

    def test_late_receipt_survives(self):
        player = self.player
        old = self.prepare()
        th = threading.Thread(target=player.deliver, args=(old,))
        th.start()
        self.assertTrue(player.k.started.wait(timeout=1))
        player.picture(16000, Path("another.png"))
        player.k.release.set()
        th.join(timeout=1)
        self.assertFalse(th.is_alive())
        player.deliver(old)
        self.assertEqual(player.pad.presses, ["7"])
        self.assertEqual([e["action"] for e in player.log if e["kind"] == "receipt_committed"], [1])

    def test_partial_is_not_permission(self):
        player = self.player
        player.request(3200, "draft", np.ones(3200), None)
        player.memo = (player.rev, response("6"))
        player.deliver(player.key())
        self.assertFalse(player.pad.presses)

    def test_changed_pcm_rejects_old(self):
        old = self.prepare()
        self.player.request(5120, "draft", np.ones(5120), None)
        self.player.deliver(old)
        self.assertFalse(self.player.pad.presses)

    def test_bad_packet_invalidates_old(self):
        old = self.prepare()
        with self.assertRaises(ValueError):
            self.player.packet(5120, np.full(320, np.nan))
        self.player.deliver(old)
        self.assertFalse(self.player.pad.presses)


class SlowKernel:
    """Hold the writer inside an inference call while the producer keeps running."""

    def __init__(self, *_):
        self.tokens = 1
        self.images = []
        self.queries = []
        self.started = threading.Event()
        self.release = threading.Event()
        self.done = threading.Event()

    def frame(self, picture):
        self.images.append(picture.getpixel((0, 0)))

    def decide(self, segment, pcm, text):
        self.queries.append((segment, pcm.copy(), text))
        self.started.set()
        if not self.release.wait(timeout=2):
            raise TimeoutError("Test did not release inference")
        return response(str(len(self.queries)))

    def receipt(self, _):
        self.done.set()


class Writer(unittest.TestCase):
    def setUp(self):
        with patch("openskydive_omni.runner.Kernel", SlowKernel):
            self.player = Play(Device(), None, "pause")
        self.image = Image.new("RGB", (64, 64), "red")
        self.addCleanup(self.player.close)
        self.addCleanup(self.player.k.release.set)

    def test_pending_bounded_and_stale_result_cannot_apply(self):
        player = self.player
        player.start()
        with player.lock:
            player.picture(0, self.image)
            self.image.paste("black", (0, 0, 64, 64))
        voice = np.ones(320, np.float32)
        quiet = np.zeros(320, np.float32)
        player.packet(320, voice)
        player.packet(640, quiet)
        self.assertTrue(player.k.started.wait(timeout=1))
        # Simulate a producer reusing a mutable image and packet backing store.
        for i in range(10):
            self.image.paste((i, i, i), (0, 0, 64, 64))
            player.picture(640, self.image)
        for i in range(40):
            player.packet(960 + i * 640, voice)
            player.packet(1280 + i * 640, quiet)
        for i in range(5):
            player.packet(26560 + i * 320, quiet)
        voice.fill(0)
        self.assertEqual([job[0] for job in player._pending], ["frame", "frame", "infer", "seal"])
        player.k.release.set()
        self.assertTrue(player.k.done.wait(timeout=1))
        player.close()
        self.assertEqual(player.k.images, [(255, 0, 0), (8, 8, 8), (9, 9, 9)])
        self.assertEqual(len(player.k.queries), 2)
        self.assertTrue((player.k.queries[1][1][:320] == 1).all())
        self.assertEqual(player.pad.presses, ["2"])
        self.assertEqual(sum(e["kind"] == "cancelled" for e in player.log), 1)
        self.assertEqual(sum(e["kind"] == "receipt_committed" for e in player.log), 1)
        self.assertFalse(player._worker.is_alive())

    def test_close_invalidates_confirmed_pending_inference(self):
        player = self.player
        player.start()
        player.picture(0, self.image)
        player.packet(320, np.ones(320))
        player.packet(640, np.zeros(320))
        self.assertTrue(player.k.started.wait(timeout=1))
        for i in range(5):
            player.packet(960 + i * 320, np.zeros(320))
        self.assertEqual(player.rev, player.confirmed)
        th = threading.Thread(target=player.close)
        th.start()
        with player._ready:
            self.assertTrue(player._ready.wait_for(lambda: player.finished, timeout=1))
        player.k.release.set()
        th.join(timeout=1)
        self.assertFalse(th.is_alive())
        player.close()
        self.assertEqual(sum(e["kind"] == "end" for e in player.log), 1)
        self.assertFalse(player.pad.presses)
        self.assertFalse(player._worker.is_alive())
        with self.assertRaises(RuntimeError):
            player.start()

    def test_oversized_frame_latches_host(self):
        self.player.start()
        with self.assertRaises(ValueError):
            self.player.picture(0, Image.new("RGB", (1, 1025)))
        self.assertEqual(self.player.pad.halt, "invalid_frame")

    def test_worker_error_reaches_caller_and_thread_exits(self):
        with patch("openskydive_omni.runner.Kernel", SlowKernel):
            player = Play(Device(), None, "stream")
        failed = threading.Event()

        def broken(_):
            failed.set()
            raise RuntimeError("image encoder failed")

        player.k.frame = broken
        player.start()
        player.picture(0, self.image)
        self.assertTrue(failed.wait(timeout=1))
        with self.assertRaisesRegex(RuntimeError, "image encoder failed"):
            player.close()
        self.assertFalse(player._worker.is_alive())
        self.assertFalse(player.pad.presses)

    def test_clip_length_and_path_checks(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            clip = root / "clip"
            clip.mkdir()
            with wave.open(str(root / "out.wav"), "wb") as f:
                f.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                f.writeframes(bytes(320))
            with self.assertRaisesRegex(ValueError, "clip directory"):
                self.player.run(clip, {"wav": "../out.wav", "frames": ["frame.png"]})
            with self.assertRaisesRegex(ValueError, "one picture"):
                self.player.run(root, {"wav": "out.wav", "frames": ["frame.png"]})
            self.assertIsNone(self.player._worker)


if __name__ == "__main__":
    unittest.main()
