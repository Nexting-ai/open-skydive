"""Command line for the local OpenSkydive Omni experiment."""

import argparse
import json
import os
import sys
import wave
from pathlib import Path

from .media import Clip


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("demo", help="inspect recorded decisions offline, no model required")
    for name, description in (
        ("check", "validate local media without loading a model"),
        ("run", "run a verified model on the virtual keypad"),
    ):
        sub = commands.add_parser(name, help=description)
        sub.add_argument("wav", type=Path)
        sub.add_argument(
            "--boards", default="25", help="one board per second, last held (25,52 or 67)"
        )
        if name == "run":
            sub.add_argument(
                "--omni", type=Path, required=True, help="verified local Qwen snapshot"
            )
            sub.add_argument("--asr", type=Path, required=True, help="local stop detector")
            sub.add_argument(
                "--mode", choices=("stream", "pause", "native", "text"), default="stream"
            )
            sub.add_argument(
                "--events",
                action="store_true",
                help="include full event trace, which can contain transcripts",
            )
    args = parser.parse_args(argv)
    try:
        if args.command == "demo":
            from .demo import replay

            report = replay()
        else:
            clip = Clip.read(args.wav, args.boards)
            report = {"source_samples": clip.samples, "boards": clip.frames, "packet_ms": 20}
            if args.command == "run":
                os.environ.update(
                    HF_HUB_OFFLINE="1", USE_HUB_KERNELS="0", HF_HUB_DISABLE_TELEMETRY="1"
                )
                from .runtime import Engine

                engine = Engine.load(args.omni, args.asr)
                events = engine.play(clip, args.mode)
                report.update(
                    mode=args.mode,
                    device="virtual keypad",
                    ready_ms=engine.ready_ms,
                    decisions=sum(e["kind"] == "prediction" for e in events),
                    keys=[e["key"] for e in events if e["kind"] == "apply"],
                    stop=[e["kind"] for e in events if e["kind"] in ("host_stop", "model_stop")],
                    events=events
                    if args.events
                    else [
                        {k: v for k, v in e.items() if k != "raw"}
                        for e in events
                        if e["kind"]
                        in {
                            "frame_committed",
                            "apply",
                            "readback",
                            "receipt_committed",
                            "malformed",
                            "host_stop",
                            "model_stop",
                            "expired_audio",
                            "await_input",
                            "end",
                        }
                    ],
                )
        print(json.dumps(report, indent=2, ensure_ascii=False, allow_nan=False))
    except ImportError as exc:
        print(
            f"Inference dependencies unavailable ({exc}). See setup/ and README.md.",
            file=sys.stderr,
        )
        return 1
    except (ValueError, RuntimeError, EOFError, OSError, wave.Error) as exc:
        print(f"Cannot run {args.command}: {exc or type(exc).__name__}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
