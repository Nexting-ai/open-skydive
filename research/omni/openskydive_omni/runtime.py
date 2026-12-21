"""Embed one guarded, in-memory keypad in a host. No capture, network or OS input."""

import math
import threading
import time
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

import numpy as np
import torch
from PIL import Image

from .guarded import GuardedPlay
from .media import PACKET_BYTES, Clip, board_image
from .runner import MAX_IMAGE_EDGE, MAX_SECONDS, PACKET, RATE, clock, load_asr, ms
from .weights import verify


class SessionClosed(RuntimeError):
    """The host or stop detector has already revoked this session."""


class Session:
    """An ordered producer of frames and 20 ms packets, with a separate model worker.

    Call frame() and audio() in capture order. stop() may come from another thread.
    Events describe this simulated keypad only. Never dispatch prediction events.
    """

    def __init__(self, player: GuardedPlay):
        self._player = player
        self._cursor = 0
        self._samples = 0
        self._frame = None

    def _open(self) -> None:
        p = self._player
        if p.error is not None:
            raise p.error
        if p.finished or p.pad.halt or p.pad.revoked.is_set():
            raise SessionClosed("Session has stopped")
        if ms(p.t) >= MAX_SECONDS * 1000:
            self.stop()
            raise RuntimeError("Session time limit reached")

    @property
    def stopped(self) -> bool:
        p = self._player
        if p.pad.revoked.is_set():
            return True
        with p.lock:
            return bool(p.finished or p.pad.halt or p.error is not None)

    def stop(self) -> None:
        """Revoke pending actions immediately, even if the worker is still computing."""
        p = self._player
        # Keep the commit gate independent of the scheduler lock held by ASR.
        p.pad.revoke()
        with p.lock:
            if not p.finished and not p.pad.halt:
                p.pad.halt = "host"
                p.event("host_cancel", self._samples)

    def frame(self, image: Image.Image, *, valid_until_ms: float | None = None) -> None:
        """Supply a fresh image with an optional earlier expiry on the session clock.

        A refresh may renew an unchanged frame for at most one second.
        An expired frame never authorizes a late virtual action.
        """
        p = self._player
        with p.lock:
            self._open()
            try:
                if not isinstance(image, Image.Image) or not (
                    0 < min(image.size) and max(image.size) <= MAX_IMAGE_EDGE
                ):
                    raise ValueError("Expected an in-memory image up to 1024 px per side")
                if valid_until_ms is not None and not math.isfinite(valid_until_ms):
                    raise ValueError("Expected a finite deadline on the session clock")
                now = ms(p.t)
                rgb = image.convert("RGB")
                identity = (rgb.size, rgb.tobytes())
                if self._frame != identity or now >= p.next_tick:
                    p.picture(self._samples, rgb)
                    self._frame = identity
                deadline = MAX_SECONDS * 1000 if valid_until_ms is None else valid_until_ms
                p.next_tick = min(now + 1000, deadline, MAX_SECONDS * 1000)
            except BaseException:
                self.stop()
                raise

    def audio(self, pcm: bytes) -> None:
        """Consume exactly 320 little-endian signed mono PCM16 samples at 16 kHz."""
        p = self._player
        with p.lock:
            self._open()
            try:
                if self._frame is None:
                    raise RuntimeError("Supply a frame before audio")
                if not isinstance(pcm, bytes) or len(pcm) != PACKET_BYTES:
                    raise ValueError("Expected a 640-byte PCM16 packet")
                if self._samples + PACKET > MAX_SECONDS * RATE:
                    raise ValueError("Session sample limit reached")
                self._samples += PACKET
                p.packet(self._samples, np.frombuffer(pcm, "<i2").astype(np.float32) / 32768)
            except BaseException:
                self.stop()
                raise

    def drain(self) -> list[dict]:
        """Return new events once, even for receipts completed during context exit."""
        p = self._player
        with p.lock:
            batch = [item.copy() for item in p.log[self._cursor :]]
            self._cursor = len(p.log)
            return batch


class Engine:
    """One warmed model and one local veto detector, with isolated sequential sessions."""

    def __init__(self, model, processor, recognizer):
        self._model = model
        self._processor = processor
        self._recognizer = recognizer
        self._busy = threading.Lock()
        self.ready_ms: float | None = None

    @classmethod
    def load(cls, omni: Path, asr: Path) -> "Engine":
        """Verify local checkpoints and run the reference comparison before accepting data."""
        from transformers import AutoProcessor, Qwen2_5OmniThinkerForConditionalGeneration

        from .probe import probe

        start = clock()
        if not torch.cuda.is_available() or "H200" not in torch.cuda.get_device_name():
            raise RuntimeError("The reference inference preset requires a CUDA H200")
        verify("omni", omni)
        verify("asr", asr)
        recognizer = load_asr(Path(asr))
        processor = AutoProcessor.from_pretrained(
            omni, local_files_only=True, trust_remote_code=False
        )
        model, info = Qwen2_5OmniThinkerForConditionalGeneration.from_pretrained(
            omni,
            local_files_only=True,
            trust_remote_code=False,
            use_safetensors=True,
            use_kernels=False,
            output_loading_info=True,
            device_map={"": "cuda"},
            dtype=torch.bfloat16,
            attn_implementation="sdpa",
        )
        model.eval().requires_grad_(False)
        unexpected = [
            name
            for name in info.get("unexpected_keys", [])
            if not name.startswith(("talker.", "token2wav."))
        ]
        if unexpected or any(v for k, v in info.items() if k != "unexpected_keys"):
            raise RuntimeError("Unexpected checkpoint load result")
        if sum(p.numel() for p in model.parameters()) != 8931813888 or any(
            p.device.type != "cuda" for p in model.parameters()
        ):
            raise RuntimeError("Unexpected model or device placement")
        probe(model, processor)
        engine = cls(model, processor, recognizer)
        engine.ready_ms = ms(start)
        return engine

    @contextmanager
    def session(self, mode: str = "stream") -> Iterator[Session]:
        """Give each task fresh state. Never queue input behind another conversation."""
        if not self._busy.acquire(blocking=False):
            raise RuntimeError("Engine already has a session")
        try:
            player = GuardedPlay(self._model, self._processor, mode, self._recognizer)
            player.start()
            try:
                yield Session(player)
            finally:
                player.close()
        finally:
            self._busy.release()

    def play(self, clip: Clip, mode: str = "stream") -> list[dict]:
        """Clock-paced developer example. Includes frame preparation in the media clock."""
        with self.session(mode) as session:
            start = session._player.t
            try:
                for offset in range(0, len(clip.pcm), PACKET_BYTES):
                    if session.stopped:
                        break
                    if offset % RATE == 0:  # At two bytes per sample this is half a second.
                        second = offset // (RATE * 2)
                        board = clip.frames[second]
                        # Never extend an old scene across a scheduled change, even
                        # if processing the next frame is delayed. Only the host knows
                        # that deadline. The model sees the current image alone.
                        end = second + 1
                        boundary = end == len(clip.frames) or clip.frames[end] != board
                        session.frame(
                            board_image(board), valid_until_ms=end * 1000 if boundary else None
                        )
                    deadline = start + (offset + PACKET_BYTES) * 1_000_000_000 // (2 * RATE)
                    time.sleep(max(0, (deadline - clock()) / 1e9))
                    if session.stopped:
                        break
                    session.audio(clip.pcm[offset : offset + PACKET_BYTES])
            except SessionClosed:
                # The writer can stop after the loop check but before frame/audio.
                # Context exit still surfaces any worker exception.
                pass
        return session.drain()
