"""Exercise the public session boundary with a delayed model and a synthetic host."""

import threading
import unittest
from importlib.util import find_spec
from unittest.mock import patch

if any(find_spec(name) is None for name in ("numpy", "torch", "PIL", "transformers")):
    raise unittest.SkipTest("Install openskydive-omni[inference] to test streaming")

import torch
from PIL import Image

from openskydive_omni.media import board_image
from openskydive_omni.runtime import Engine


class SilentASR:
    def create_stream(self):
        return self

    def accept_waveform(self, rate, buf):
        pass

    def is_ready(self, stream):
        return False

    def get_result(self, stream):
        return ""

    def input_finished(self):
        pass


class Model:
    device = torch.device("cpu")
    tokens = 20

    def __init__(self):
        self.frames = []
        self.began = threading.Event()
        self.done = threading.Event()
        self.release = threading.Event()

    def frame(self, image):
        self.frames.append(image.size)

    def decide(self, *args):
        self.began.set()
        if not self.release.wait(3):
            raise TimeoutError("test did not release mock model")
        return {"raw": "5", "terminator": "<|im_end|>"}

    def receipt(self, key):
        self.done.set()


class SessionTest(unittest.TestCase):
    def setUp(self):
        self.model = Model()
        self.engine = Engine(self.model, None, SilentASR())
        self.enterContext(patch("openskydive_omni.runner.Kernel", return_value=self.model))
        self.board = board_image("25")

    def request(self, session):
        session.frame(self.board)
        session.audio(b"\x00\x10" * 320)
        for _ in range(6):
            session.audio(bytes(640))
        self.assertTrue(self.model.began.wait(2))

    def test_guarded_readback_and_independent_sessions(self):
        self.model.release.set()
        with self.engine.session("pause") as session:
            with self.assertRaises(RuntimeError), self.engine.session():
                self.fail("shared a session")
            session.frame(self.board)
            self.request(session)
            self.assertTrue(self.model.done.wait(2))
            events = session.drain()
            self.assertEqual([e["key"] for e in events if e["kind"] == "apply"], ["5"])
            self.assertEqual([e["keys"] for e in events if e["kind"] == "readback"], ["5"])
            self.assertEqual(self.model.frames, [self.board.size])
        self.assertEqual((events + session.drain())[-1]["kind"], "end")
        self.assertEqual(session.drain(), [])
        with self.engine.session() as other:
            self.assertEqual(other.drain(), [])
            self.assertFalse(other.stopped)
        with self.assertRaises(RuntimeError):
            session.audio(bytes(640))

    def test_host_stop_before_model_return(self):
        with self.engine.session() as session:
            try:
                self.request(session)
                session.stop()
                session.stop()
                self.assertTrue(session.stopped)
            finally:
                self.model.release.set()
        events = [e["kind"] for e in session.drain()]
        self.assertEqual(events.count("host_cancel"), 1)
        self.assertNotIn("apply", events)
        self.assertFalse(self.model.done.is_set())

    def test_frame_replacement_revokes_pending_commit(self):
        with self.engine.session() as session:
            try:
                self.request(session)
                session.frame(board_image("52"))
            finally:
                self.model.release.set()
        events = session.drain()
        self.assertEqual([e["scene"] for e in events if e["kind"] == "frame"], [1, 2])
        self.assertFalse(any(e["kind"] == "apply" for e in events))

    def test_bad_media_fails_closed(self):
        with self.engine.session() as session:
            with self.assertRaises(RuntimeError):
                session.audio(bytes(640))
            self.assertTrue(session.stopped)
        with self.engine.session() as session:
            session.frame(self.board)
            with self.assertRaises(ValueError):
                session.audio(bytes(638))
            self.assertTrue(session.stopped)
        with self.engine.session() as session:
            with self.assertRaises(ValueError):
                session.frame(Image.new("RGB", (1025, 1)))
            self.assertTrue(session.stopped)

    def test_scheduled_frame_change_expires_before_the_reader_advances(self):
        # The final packet and the next image are due at exactly t=1000 ms.
        # Hold the reader there while the independent model writer returns.
        from openskydive_omni.media import Clip
        from openskydive_omni.runtime import Session

        now = 0
        self.model.release.set()
        observed = threading.Event()
        original = Session.audio
        from openskydive_omni.runner import Play

        def deliver(player, key):
            original_deliver(player, key)
            observed.set()

        original_deliver = Play.deliver

        def feed(session, packet):
            original(session, packet)
            if session._samples == 16000:
                self.assertTrue(observed.wait(2))

        def sleep(seconds):
            nonlocal now
            now += round(seconds * 1e9)

        self.enterContext(patch("openskydive_omni.runtime.clock", side_effect=lambda: now))
        self.enterContext(patch("openskydive_omni.runner.clock", side_effect=lambda: now))
        self.enterContext(patch("openskydive_omni.runtime.time.sleep", sleep))
        self.enterContext(patch.object(Session, "audio", feed))
        self.enterContext(patch.object(Play, "deliver", deliver))
        clip = Clip(b"\0\x10" * 14080 + bytes(2 * (32000 - 14080)), ("25", "52"), 32000)
        events = self.engine.play(clip, "native")
        self.assertTrue(any(e["kind"] == "await_input" for e in events))
        self.assertFalse(any(e["kind"] == "apply" for e in events))

    def test_stop_wins_even_while_asr_owns_scheduler_lock(self):
        # Hold the same lock ASR uses. Neither the writer nor stop's bookkeeping
        # can take it. The independent commit gate must already be revoked.
        with self.engine.session("pause") as session:
            player = session._player
            stop = threading.Thread(target=session.stop)
            try:
                self.request(session)
                with player.lock:
                    stop.start()
                    self.assertTrue(player.pad.revoked.wait(1))
                    self.assertTrue(session.stopped)
                    self.assertEqual(
                        player.pad.commit(
                            segment=1, key="5", end="<|im_end|>", confirmed=True, current=True
                        ),
                        "blocked",
                    )
                    self.model.release.set()
            finally:
                self.model.release.set()
                if stop.ident is not None:
                    stop.join(2)
        self.assertFalse(stop.is_alive())
        self.assertNotIn("apply", [e["kind"] for e in session.drain()])

    def test_stop_during_frame_preparation_preserves_the_result(self):
        from openskydive_omni.media import Clip
        from openskydive_omni.runner import Play

        stopped = threading.Event()
        original_emit = Play.emit

        def emit(player, kind, **fields):
            original_emit(player, kind, **fields)
            if kind == "model_stop":
                stopped.set()

        def finish(*_args):
            self.assertTrue(self.model.release.wait(2))
            return {"raw": "X", "terminator": "<|im_end|>"}

        self.model.decide = finish

        def board(name):
            if self.model.release.is_set():
                return self.board
            if delivered.is_set():
                self.model.release.set()
                self.assertTrue(stopped.wait(2))
            delivered.set()
            return self.board

        delivered = threading.Event()
        self.enterContext(patch.object(Play, "emit", emit))
        self.enterContext(patch("openskydive_omni.runtime.board_image", board))
        self.enterContext(patch("openskydive_omni.runtime.time.sleep", lambda _: None))
        events = self.engine.play(Clip(b"\0\x10" * 3200 + bytes(25600), ("25",), 16000), "native")
        self.assertIn("model_stop", [e["kind"] for e in events])
