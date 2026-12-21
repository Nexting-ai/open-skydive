"""Inspect a real correction and exercise the same virtual key policy, offline."""

import json
from importlib.resources import files

from .safety import Keypad


def replay() -> dict:
    """Read only recorded decisions. Recheck the two traces on independent keypads."""
    trace = json.loads(files(__package__).joinpath("data/correction.json").read_bytes())
    pad = Keypad()
    decisions = {}
    revisions = []
    confirmed = None
    for event in trace["model_only"]:
        epoch = event["epoch"]
        if event["kind"] == "prediction":
            decisions[epoch] = event
            if event["segment"] == 1 and (not revisions or revisions[-1] != event["raw"]):
                revisions.append(event["raw"])
        elif event["kind"] == "final":
            confirmed = epoch
        elif event["kind"] == "apply":
            decision = decisions[epoch]
            outcome = pad.commit(
                segment=event["segment"],
                key=decision["raw"],
                end=decision["terminator"],
                confirmed=confirmed == epoch,
                current=event["key"] == decision["raw"],
            )
            if outcome != "apply":
                raise ValueError("The virtual key policy rejected a recorded press")
        elif event["kind"] == "readback" and event["keys"] != "".join(pad.presses):
            raise ValueError("Readback disagrees with the recorded state")

    guarded = Keypad()
    for event in trace["guard_replay"]:
        if event["kind"] == "host_stop":
            guarded.stop_if_explicit("停止")
        elif event["kind"] == "apply":
            decision = decisions[event["epoch"]]
            if (
                decision["raw"] != event["key"]
                or guarded.commit(
                    segment=event["segment"],
                    key=event["key"],
                    end=decision["terminator"],
                    confirmed=True,
                    current=True,
                )
                != "apply"
            ):
                raise ValueError("Invalid press in the guard replay")
    if (
        not guarded.halt
        or guarded.commit(segment=2, key="7", end="<|im_end|>", confirmed=True, current=True)
        != "blocked"
    ):
        raise ValueError("A stop must block all subsequent keys")
    return {
        "source": "recorded model and separate stop replay",
        "track": trace["track"],
        "draft_changes": revisions,
        "model_only_keys": pad.presses,
        "guard_replay_keys": guarded.presses,
        "after_stop": "blocked",
    }
