// SPDX-License-Identifier: MIT
// Run with node --experimental-strip-types Runtime/example.ts
import assert from "node:assert/strict";
import { setImmediate as flush } from "node:timers/promises";
import { ActionJournal } from "./action-journal.ts";
import { EmbeddedTurn } from "./embedded.ts";

const journal = new ActionJournal(); // One per authorized task.
const history: string[] = [];
const clicks: string[] = [];
const buttons = ["Blue", "Green"];
let scene = 1;
let firstDraft: AbortSignal | undefined;

type Plan = { scene: number; target: string };
const turn = new EmbeddedTurn<number, Plan, boolean>({
  maxAgeMs: 500,
  maxDrafts: 2,
  authorized: () => !journal.blocked,
  trace: draft => draft,
  async observe() { return scene; }, // Replace with your authorized view.
  async decide({ text, frame, signal }) {
    // Stand-in for your agent's read-only planner. Never dispatch from here.
    firstDraft ??= signal;
    const target = buttons.find(label => text === "Select " + label);
    if (!target) throw Error("No match");
    return { scene: frame, target };
  },
});

try {
  await turn.sample();
  turn.draft(1, "Select Blue");
  await flush(); // Let the first prediction run before the correction.
  turn.draft(2, "Select Green");
  assert.ok(firstDraft?.aborted);
  assert.deepEqual(clicks, []);

  const ticket = turn.final("Select Green");
  assert.ok(ticket?.reused);
  const plan = await ticket.result;
  assert.ok(plan && turn.current(ticket));

  await journal.dispatch(async () => {
    // The real device must also check permission, focus and target identity.
    if (!turn.current(ticket) || plan.scene !== scene) throw Error("Stale plan");
    clicks.push(plan.target);
    scene++;
    return plan.target;
  }, (target, id) => {
    history.push("applied " + id + ": " + target);
    return "applied";
  });
  assert.deepEqual(clicks, ["Green"]);
  assert.deepEqual(history, ["applied 1: Green"]);
  console.log("Blue cancelled. Green draft reused. Receipt:", history[0]);
} finally {
  turn.interrupt();
  journal.close();
}
