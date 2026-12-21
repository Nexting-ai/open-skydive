"""Independent speech veto for the simulated keypad."""

from collections import deque

import numpy as np

from .runner import QUIET_PACKETS, RATE, Play, voiced


class GuardedPlay(Play):
    """A recognizer can block the model, never choose a key for it.

    In text mode the command transcript comes from a separate ASR stream.
    Stream, pause and native pass only PCM to the action model.
    """

    def __init__(self, m, p, mode: str, asr):
        if asr is None:
            raise ValueError("A local stop detector is required")
        super().__init__(m, p, mode, asr)
        self.recognizer = asr
        self.stop_stream = None
        self.pre: deque[np.ndarray] = deque(maxlen=5)
        self.silence = 0

    def _check(self, sample: int, buf: np.ndarray) -> None:
        speech = voiced(buf)
        if self.stop_stream is None:
            if not speech:
                self.pre.append(buf)
                return
            self.stop_stream = self.recognizer.create_stream()
            for packet in self.pre:
                self.stop_stream.accept_waveform(RATE, packet)
            self.pre.clear()
        stream = self.stop_stream
        self.silence = 0 if speech else self.silence + 1
        stream.accept_waveform(RATE, buf)
        if self.silence >= QUIET_PACKETS:
            stream.accept_waveform(RATE, np.zeros(6400, np.float32))
            stream.input_finished()
            self.stop_stream = None
            self.silence = 0
        while self.recognizer.is_ready(stream):
            self.recognizer.decode_stream(stream)
        if self.pad.stop_if_explicit(self.recognizer.get_result(stream)):
            self.event("host_stop", sample)

    def _accept(self, sample: int, buf: np.ndarray) -> None:
        # Play.packet holds the lock until the veto has run on this input.
        # Even a result already on its way back cannot bypass an ASR error.
        try:
            self._check(sample, buf)
        except BaseException:
            self.pad.halt = "recognizer_error"
            self.event("stop_detector_failed", sample)
            raise
        if not self.pad.halt:
            super()._accept(sample, buf)
