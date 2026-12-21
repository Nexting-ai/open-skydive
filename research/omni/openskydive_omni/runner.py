"""A clock-paced media reader and one model writer for a virtual keypad.

Use GuardedPlay for application experiments. Play implements the scheduler
without an independent speech veto, for offline comparisons only.
"""

import threading
import time
import wave
from collections import deque
from pathlib import Path
from typing import Any

import numpy as np
import torch
from PIL import Image

from .kernel import Kernel
from .safety import Keypad

RATE = 16_000
PACKET = 320  # 20 ms
QUIET_PACKETS = 6
DRAFT_PACKETS = 8
MAX_SECONDS = 300
MAX_IMAGE_EDGE = 1024
MODES = ("stream", "pause", "native", "text")

clock = time.perf_counter_ns


def ms(start: int) -> float:
    return round((clock() - start) * 1e-6, 3)


def sync(device: torch.device) -> None:
    if device.type == "cuda":
        torch.cuda.synchronize(device)


def load_asr(directory: Path):
    """Load the local Zipformer snapshot. All weights must already be present."""
    import sherpa_onnx

    files = {
        name: str(directory / f"{name}-epoch-99-avg-1.int8.onnx")
        for name in ("encoder", "decoder", "joiner")
    }
    return sherpa_onnx.OnlineRecognizer.from_transducer(
        **files,
        tokens=str(directory / "tokens.txt"),
        num_threads=1,
        enable_endpoint_detection=False,
    )


def voiced(buf: np.ndarray) -> bool:
    return bool(np.max(np.abs(buf)) > 0.004)


def _asset(folder: Path, name: str) -> Path:
    path = (folder / name).resolve()
    if not path.is_relative_to(folder) or not path.is_file():
        raise ValueError("Expected a file inside the clip directory")
    return path


def _check_size(image: Image.Image) -> None:
    if min(image.size) < 1 or max(image.size) > MAX_IMAGE_EDGE:
        raise ValueError("Each frame dimension must be between 1 and 1024 pixels")


class Play:
    """One short clip, one scheduler, one owner of the revisable model cache.

    The input producer holds the lock only for scheduler state, never for
    model inference. A different producer may invalidate a candidate while
    the model is busy. Only the writer records effects and returns receipts.
    """

    @torch.inference_mode()
    def __init__(self, m, p, mode: str, asr=None):
        if mode not in MODES:
            raise ValueError(f"Expected one of {MODES}")
        if mode == "text" and asr is None:
            raise ValueError("Text mode requires a local recognizer")
        self.mode = mode
        self.lock = threading.RLock()
        self._ready = threading.Condition(self.lock)
        self._worker: threading.Thread | None = None
        self._pending: deque[tuple[str, dict[str, int], Any]] = deque()
        self.log: list[dict] = []
        self.pad = Keypad()
        self.rev = self.segment = self.scene = 0
        self.error: BaseException | None = None
        self.finished = False
        self.confirmed: int | None = None
        self.memo: tuple[int, dict] | None = None
        self.speech: list[np.ndarray] = []
        self.quiet = 0
        self.guessed = None
        self.active = False
        self.last_voiced_scene = None
        self.asr = asr if mode == "text" else None
        self.device = m.device
        self.next_tick = float("inf")
        t = clock()
        self.k = Kernel(m, p)
        sync(self.device)
        self.prepare_ms = ms(t)

    def start(self) -> None:
        """Begin the clip clock. Each instance owns exactly one media timeline."""
        with self.lock:
            if self._worker is not None or self.finished:
                raise RuntimeError("Create a new player for each clip")
            self.t = clock()
            worker = threading.Thread(target=self.writer, name="omni-inference")
            worker.start()
            self._worker = worker

    def close(self) -> None:
        """Cancel pending work, finish any already-issued receipt, surface worker errors."""
        self.pad.revoke()
        with self._ready:
            worker = self._worker
            if not self.finished:
                self.finished = True
                self.confirmed = self.guessed = self.memo = None
                self._pending.clear()
                self.speech.clear()
                if worker is not None:
                    self.emit("end")
                self._ready.notify_all()
        if worker is not None and worker is not threading.current_thread():
            worker.join()
        if self.error is not None:
            raise self.error

    def key(self) -> dict[str, int]:
        return {"epoch": self.rev, "segment": self.segment, "scene": self.scene}

    def emit(self, kind: str, **attrs) -> None:
        self.log.append(dict(ms=ms(self.t), kind=kind, **attrs))

    def event(self, kind: str, sample: int, **attrs) -> None:
        """Advance the revision under the lock. Never keep superseded PCM jobs."""
        self.rev += 1
        self.confirmed = self.guessed = self.memo = None
        while self._pending and self._pending[-1][0] != "frame":
            op, key, _ = self._pending.pop()
            if op == "infer":
                self.emit("skipped", **key)
        self.emit(kind, sample=sample, **self.key(), **attrs)

    def _enqueue(self, op: str, payload=None) -> None:
        self._pending.append((op, self.key(), payload))
        self._ready.notify()

    def picture(self, sample: int, path: Path | Image.Image) -> None:
        """Publish a changed picture. Keep disk files immutable through playback.

        Images passed in memory are copied before returning. Neither path
        accepts dimensions larger than 1024 pixels on either axis.
        """
        with self.lock:
            if self.finished or self.pad.halt or self.error is not None:
                return
            self.scene += 1
            self.event("frame", sample)
            if isinstance(path, Image.Image):
                try:
                    _check_size(path)
                    path = path.convert("RGB")
                except (ValueError, OSError):
                    self.pad.halt = "invalid_frame"
                    raise
            # The kernel retains only the previous and current image. If the
            # producer outruns it, preserve that pair and explicitly log drops.
            if len(self._pending) == 2:
                _, key, _ = self._pending.popleft()
                self.emit("frame_skipped", **key)
            self._enqueue("frame", path)

    def request(self, sample: int, kind: str, pcm: np.ndarray | None, text: str | None) -> None:
        with self.lock:
            if self.finished or self.pad.halt or self.error is not None:
                return
            # A segment's PCM is append-only. A quiet draft and a final can
            # share a revision only for exactly the same input prefix.
            size = len(pcm) if pcm is not None else None
            identity = (self.scene, self.segment, size, text)
            same = self.guessed == identity
            if same:
                self.emit(kind, sample=sample, **self.key(), samples_used=size, text=text)
            else:
                self.event(kind, sample, samples_used=size, text=text)
                self.guessed = identity
                self._enqueue("infer", (pcm, text))
            if kind == "final":
                self.confirmed = self.rev
                if same:
                    self._enqueue("seal")

    def packet(self, sample: int, buf: np.ndarray) -> None:
        """Accept one 20 ms packet. sample counts through the end of that packet."""
        with self.lock:
            if self.finished or self.pad.halt or self.error is not None:
                return
            if (
                not isinstance(buf, np.ndarray)
                or buf.shape != (PACKET,)
                or buf.dtype.kind != "f"
                or not np.isfinite(buf).all()
                or np.max(np.abs(buf)) > 1
            ):
                self.pad.halt = "invalid_audio"
                self.event("invalid_audio", sample)
                raise ValueError("Expected 320 finite 16 kHz mono samples in [-1, 1]")
            if len(self.speech) >= MAX_SECONDS * RATE // PACKET:
                self.pad.halt = "audio_overflow"
                self.event("audio_overflow", sample)
                raise ValueError("Active utterance exceeds 300 seconds")
            self._accept(sample, buf.astype(np.float32, copy=True))

    def _accept(self, sample: int, buf: np.ndarray) -> None:
        active = voiced(buf)
        if not self.active:
            if not active:
                return
            self.segment += 1
            self.event("voice", sample)
            self.active = True
            if self.asr is not None:
                self.transcriber = self.asr.create_stream()
        if active and self.quiet:
            self.event("resume", sample)
        self.quiet = 0 if active else self.quiet + 1
        self.speech.append(buf)
        end = self.quiet >= QUIET_PACKETS
        if active:
            self.last_voiced_scene = self.scene
        if self.last_voiced_scene != self.scene:
            if end:
                self.emit("expired_audio", **self.key())
        elif self.mode == "text":
            self._transcribe(sample, buf, end)
        elif end:
            # Exactly the prefix used for a first-quiet draft. The remaining
            # five packets only confirm silence, adding no future information.
            prefix = np.concatenate(self.speech[: 1 - QUIET_PACKETS])
            self.request(sample, "final", prefix, None)
        elif self.mode in ("stream", "pause") and len(self.speech) >= 2:
            periodic = self.mode == "stream" and active and len(self.speech) % DRAFT_PACKETS == 0
            if periodic or self.quiet == 1:
                self.request(sample, "draft", np.concatenate(self.speech), None)
        if end:
            self.speech.clear()
            self.active = False
            self.quiet = 0

    def _transcribe(self, sample: int, buf: np.ndarray, end: bool) -> None:
        stream = self.transcriber
        stream.accept_waveform(RATE, buf)
        if end:
            stream.accept_waveform(RATE, np.zeros(6400, np.float32))
            stream.input_finished()
        while self.asr.is_ready(stream):
            self.asr.decode_stream(stream)
        if end:
            self.request(sample, "final", None, self.asr.get_result(stream))

    def deliver(self, key: dict[str, int]) -> None:
        # The version check, virtual press, and readback are atomic. A later
        # user turn may cancel further work, but cannot revoke this receipt.
        with self.lock:
            if (
                self.finished
                or self.pad.halt
                or key != self.key()
                or self.confirmed != self.rev
                or self.memo is None
                or self.memo[0] != self.rev
            ):
                return
            self.confirmed = None
            out = self.memo[1]
            raw = out["raw"]
            if ms(self.t) >= self.next_tick:
                self.emit("await_input", **key)
                return
            status = self.pad.commit(
                segment=self.segment,
                key=raw,
                end=out["terminator"],
                confirmed=True,
                current=True,
            )
            if status != "apply":
                self.emit(status, **key, raw=raw)
                return
            num = len(self.pad.presses)
            self.emit("apply", action=num, key=raw, **key)
            self.emit("readback", action=num, keys="".join(self.pad.presses), **key)
        self.k.receipt(raw)
        sync(self.device)
        with self.lock:
            self.emit("receipt_committed", action=num, **key)

    @torch.inference_mode()
    def writer(self) -> None:
        """Consume only the current proposal. All model/cache writes stay serialized."""
        try:
            while True:
                with self._ready:
                    self._ready.wait_for(lambda: self.finished or self._pending)
                    if self.finished:
                        return
                    op, key, arg = self._pending.popleft()
                    if self.pad.halt:
                        continue
                    if op == "infer":
                        pcm, text = arg
                        if text == "":
                            self.emit("empty_transcript", **key)
                            continue
                        self.emit("model_start", **key)
                if op == "frame":
                    if isinstance(arg, Image.Image):
                        self.k.frame(arg)
                    else:
                        with Image.open(arg) as im:
                            _check_size(im)
                            self.k.frame(im.convert("RGB"))
                    sync(self.device)
                    with self.lock:
                        self.emit("frame_committed", **key, cached=self.k.tokens)
                    continue
                if op == "seal":
                    self.deliver(key)
                    continue
                pred = self.k.decide(key["segment"], pcm, text)
                with self.lock:
                    self.emit("prediction", **key, **pred)
                    if self.finished or self.pad.halt or key != self.key():
                        self.emit("cancelled", **key)
                        continue
                    self.memo = key["epoch"], pred
                self.deliver(key)
        except BaseException as exc:  # noqa: BLE001 - re-raised by close() after the join
            with self.lock:
                self.error = exc
                self.confirmed = None
                self._pending.clear()

    def run(self, folder: Path, entry: dict) -> dict:
        """Replay 16 kHz PCM and one frame per second at their original cadence."""
        folder = Path(folder).resolve()
        frames = entry["frames"]
        if not 1 <= len(frames) <= MAX_SECONDS:
            raise ValueError("Expected 1 to 300 one-second frames")
        expected = RATE * len(frames)
        with wave.open(str(_asset(folder, entry["wav"])), "rb") as f:
            if (f.getframerate(), f.getnchannels(), f.getsampwidth()) != (RATE, 1, 2):
                raise ValueError("Expected 16 kHz mono 16-bit PCM")
            if f.getnframes() != expected:
                raise ValueError("Expected one picture per second of audio")
            pcm = np.frombuffer(f.readframes(expected), "<i2").astype("float32") / 32768
        if len(pcm) != expected:
            raise ValueError("Truncated WAV")

        peak = 0.0
        prev = None
        self.start()
        try:
            for n in range(0, len(pcm), PACKET):
                if n % RATE == 0:
                    name = frames[n // RATE]
                    with self.lock:
                        if name != prev:
                            self.picture(n, _asset(folder, name))
                            prev = name
                        self.next_tick = (n // RATE + 1) * 1000
                wait = self.t + (n + PACKET) * (1_000_000_000 // RATE)
                while clock() < wait:
                    time.sleep(max(0, (wait - clock()) * 1e-9))
                peak = max(peak, (clock() - wait) * 1e-6)
                self.packet(n + PACKET, pcm[n : n + PACKET])
                if self.error is not None:
                    raise self.error
        finally:
            self.close()
        return {
            "id": entry["id"],
            "prompt_ms": self.prepare_ms,
            "packets": len(pcm) // PACKET,
            "max_packet_lag_ms": round(peak, 3),
            "events": self.log,
        }
