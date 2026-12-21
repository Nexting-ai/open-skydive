"""Bounded in-memory inputs. No system audio device or screen access."""

import wave
from dataclasses import dataclass
from importlib.resources import files
from pathlib import Path

RATE = 16_000
PACKET_BYTES = 640
BOARDS = ("25", "52", "67")
MAX_SECONDS = 30


@dataclass(frozen=True)
class Clip:
    pcm: bytes
    frames: tuple[str, ...]
    samples: int

    @classmethod
    def read(cls, path: Path, boards: str = "25") -> "Clip":
        """Read PCM16 mono, append at least half a second of silence and hold the last frame."""
        if not path.is_file() or path.stat().st_size > 2 * 1024 * 1024:
            raise ValueError("Expected a local WAV up to 2 MiB")
        with wave.open(str(path), "rb") as f:
            if (f.getnchannels(), f.getframerate(), f.getsampwidth(), f.getcomptype()) != (
                1,
                RATE,
                2,
                "NONE",
            ):
                raise ValueError("Expected 16 kHz mono signed 16-bit PCM WAV")
            n = f.getnframes()
            if not RATE // 10 <= n <= RATE * MAX_SECONDS:
                raise ValueError(f"Use 0.1 to {MAX_SECONDS} seconds of synthetic speech")
            raw = f.readframes(n)
            if len(raw) != 2 * n:
                raise ValueError("Incomplete PCM data")
        sequence = tuple(boards.split(","))
        if len(sequence) > (n + RATE - 1) // RATE or any(name not in BOARDS for name in sequence):
            raise ValueError("Specify up to one board per second, e.g. 25,52 or 67")
        seconds = (n + RATE // 2 + RATE - 1) // RATE
        frames = sequence + (sequence[-1],) * (seconds - len(sequence))
        return cls(raw + bytes(2 * (seconds * RATE - n)), frames, n)


def board_image(name: str):
    from PIL import Image

    if name not in BOARDS:
        raise ValueError("Unknown virtual board")
    source = files(__package__).joinpath("data", name + ".png")
    with source.open("rb") as fh, Image.open(fh) as image:
        return image.convert("RGB")
