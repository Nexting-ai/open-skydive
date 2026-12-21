"""Run all four protected schedules against one clip with a single warm model."""

import argparse
import json
import os
from pathlib import Path

from openskydive_omni.media import Clip


def compare(engine, clip):
    """Report decisions and actual virtual effects separately. No ground truth is assumed."""
    for mode in ("native", "pause", "stream", "text"):
        events = engine.play(clip, mode)
        yield {
            "mode": mode,
            "inference_calls": sum(e["kind"] == "model_start" for e in events),
            "keys": [e["key"] for e in events if e["kind"] == "apply"],
            "readbacks": [e["keys"] for e in events if e["kind"] == "readback"],
            "applied_at_ms": [e["ms"] for e in events if e["kind"] == "apply"],
            "stop_at_ms": [e["ms"] for e in events if e["kind"] in ("host_stop", "model_stop")],
            "malformed": sum(e["kind"] == "malformed" for e in events),
        }


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("wav", type=Path)
    args.add_argument("--asr", type=Path, required=True)
    args.add_argument("--omni", type=Path, required=True)
    args.add_argument("--boards", default="25")
    opt = args.parse_args()
    clip = Clip.read(opt.wav, opt.boards)
    os.environ.update(HF_HUB_OFFLINE="1", USE_HUB_KERNELS="0", HF_HUB_DISABLE_TELEMETRY="1")
    from openskydive_omni.runtime import Engine

    engine = Engine.load(opt.omni, opt.asr)
    print(json.dumps({"ready_ms": engine.ready_ms, "time_origin": "clip start"}), flush=True)
    for row in compare(engine, clip):
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
