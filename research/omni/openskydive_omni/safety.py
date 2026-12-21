"""In-memory key policy for synthetic experiments. No device access."""

import re
import threading
import unicodedata

STOP_WORDS = frozenset(
    {"停", "停止", "停下", "停一下", "暂停", "别动", "不要动", "住手", "stop", "cancel"}
)


class Keypad:
    """At most one committed virtual key per segment, with a latched stop."""

    def __init__(self) -> None:
        self.presses: list[str] = []
        self.halt: str | None = None
        self.segments: set[int] = set()
        # This lock never covers ASR, model inference or a receipt. Host stop
        # must beat a returning decision even when the scheduler lock is busy.
        self._dispatch = threading.Lock()
        self.revoked = threading.Event()

    def revoke(self) -> None:
        with self._dispatch:
            self.revoked.set()

    def stop_if_explicit(self, words: str) -> bool:
        # Exact matches avoid treating "不要停止" as a standalone stop command.
        normalized = unicodedata.normalize("NFKC", words).lower()
        clean = re.sub(r"[\s，。.!?！？、]+", "", normalized)
        if self.halt is None and clean in STOP_WORDS:
            self.halt = "recognizer"
            return True
        return False

    def commit(self, *, segment: int, key: str, end: str, confirmed: bool, current: bool) -> str:
        with self._dispatch:
            if self.revoked.is_set() or not current or not confirmed or self.halt:
                return "blocked"
            if segment <= 0 or segment in self.segments:
                return "duplicate"
            if (
                end != "<|im_end|>"
                or not isinstance(key, str)
                or len(key) != 1
                or key not in "0123456789X"
            ):
                return "malformed"
            self.segments.add(segment)
            if key == "X":
                self.halt = "model"
                return "model_stop"
            self.presses.append(key)
            return "apply"
