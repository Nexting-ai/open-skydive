// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import { test } from "node:test";
import { setImmediate as flush } from "node:timers/promises";
import { EmbeddedTurn, type Inference } from "./embedded.ts";

type Frame = { id: number };
type Plan = string;
type Trace = { draft: boolean };

function setup(options: {
  sample?: Promise<Frame>;
  draft?: Promise<Plan>;
  final?: Promise<Plan>;
  maxAgeMs?: number;
  authorized?: () => boolean;
} = {}) {
  const observations: AbortSignal[] = [];
  const calls: Inference<Frame, Trace>[] = [];
  const turn = new EmbeddedTurn<Frame, Plan, Trace>({
    async observe(signal) {
      observations.push(signal);
      return options.sample ?? { id: observations.length };
    },
    async decide(input) {
      calls.push(input);
      return (input.trace.draft ? options.draft : options.final) ?? input.text;
    },
    trace: draft => ({ draft }),
    maxAgeMs: options.maxAgeMs ?? 500,
    maxDrafts: 2,
    authorized: () => options.authorized?.() ?? true,
  });
  return { turn, observations, calls };
}

test("a matching final shares the pending sample and draft but cannot act before the plan is ready", async () => {
  const sample = Promise.withResolvers<Frame>();
  const draft = Promise.withResolvers<Plan>();
  const { turn, observations, calls } = setup({ sample: sample.promise, draft: draft.promise });
  const warming = turn.sample();
  assert.equal(turn.draft(1, "scroll down"), undefined);
  await flush();
  assert.equal(observations.length, 1);
  assert.equal(calls.length, 0);
  sample.resolve({ id: 42 });
  await warming;
  await flush();
  assert.equal(calls.length, 1);
  assert.equal(calls[0].frame.id, 42);
  assert.equal(calls[0].trace.draft, true);

  turn.draft(3, "scroll down");
  turn.draft(2, "scroll up");
  const ticket = turn.final("scroll down");
  assert.ok(ticket?.reused);
  assert.equal(ticket.trace, calls[0].trace);
  assert.equal(turn.current(ticket), false);
  assert.equal(turn.next(ticket), undefined);
  assert.equal(turn.final("scroll up"), undefined);
  draft.resolve("move one page");
  assert.equal(await ticket.result, "move one page");
  assert.ok(turn.current(ticket));
  assert.equal(calls.length, 1);
  assert.equal(observations.length, 1);
});

test("an ineligible correction cancels speculation and blocks older partials", async () => {
  const { turn, calls } = setup();
  turn.draft(1, "scroll down");
  await flush();
  turn.draft(3, "scroll", false);
  assert.ok(calls[0].signal.aborted);
  turn.draft(2, "scroll up");
  await flush();
  assert.equal(calls.length, 1);
  const ticket = turn.final("scroll down");
  assert.ok(ticket);
  assert.equal(ticket.reused, false);
  assert.equal(await ticket.result, "scroll down");
  assert.equal(calls[1].trace.draft, false);
});

test("the draft budget limits speculation and still allows a corrected final", async () => {
  const { turn, calls } = setup();
  for (const [index, text] of ["open", "open a", "open a tab"].entries()) {
    turn.draft(index + 1, text);
    await flush();
  }
  assert.deepEqual(calls.map(call => call.text), ["open", "open a"]);
  assert.ok(calls.every(call => call.signal.aborted));
  const ticket = turn.final("open a tab");
  assert.ok(ticket);
  assert.equal(ticket.reused, false);
  assert.equal(await ticket.result, "open a tab");
  assert.deepEqual(calls.map(call => call.trace.draft), [true, true, false]);
});

test("a corrected final stays current when a cancelled draft responds late", async () => {
  const pending = Promise.withResolvers<Plan>();
  const { turn, calls } = setup({ draft: pending.promise });
  turn.draft(1, "next page");
  await flush();
  const ticket = turn.final("previous page");
  assert.ok(ticket);
  assert.ok(calls[0].signal.aborted);
  assert.equal(ticket.reused, false);
  assert.equal(await ticket.result, "previous page");
  pending.resolve("next page");
  await flush();
  assert.ok(turn.current(ticket));
});

test("expired samples are discarded and each feedback step needs a current ticket and a new view", async () => {
  const { turn, calls, observations } = setup({ maxAgeMs: 0 });
  await turn.sample();
  const first = turn.final("find a tab");
  assert.ok(first);
  await first.result;
  assert.equal(calls[0].frame.id, 2);
  const second = turn.next(first, { id: 42 });
  assert.ok(second);
  assert.equal(turn.current(first), false);
  assert.equal(turn.next(first), undefined);
  assert.equal(await second.result, "find a tab");
  assert.equal(observations.length, 2);
  const third = turn.next(second);
  assert.ok(third);
  assert.equal(await third.result, "find a tab");
  assert.ok(turn.current(third));
  assert.deepEqual(calls.map(call => call.frame.id), [2, 42, 3]);
  assert.ok(calls.every(call => !call.trace.draft));
});

test("interrupt releases the caller even when the model ignores cancellation", async () => {
  const pending = Promise.withResolvers<Plan>();
  const { turn, calls } = setup({ final: pending.promise });
  const ticket = turn.final("open a tab");
  assert.ok(ticket);
  await flush();
  assert.equal(calls.length, 1);
  turn.interrupt();
  assert.ok(ticket.signal.aborted);
  assert.equal(await ticket.result, undefined);
  pending.resolve("too late");
  await flush();
  assert.equal(turn.current(ticket), false);
  assert.equal(turn.next(ticket), undefined);
});

test("interrupt during observation permanently closes the utterance", async () => {
  const pending = Promise.withResolvers<Frame>();
  const { turn, observations, calls } = setup({ sample: pending.promise });
  const warming = turn.sample();
  turn.draft(1, "scroll");
  await flush();
  turn.interrupt();
  assert.ok(observations[0].aborted);
  assert.equal(await warming, undefined);
  pending.resolve({ id: 1 });
  turn.draft(2, "scroll up");
  assert.equal(turn.final("scroll up"), undefined);
  await flush();
  assert.equal(calls.length, 0);
  assert.equal(observations.length, 1);
});

test("the host can withdraw authorization between receiving a plan and acting", async () => {
  let allowed = true;
  const { turn } = setup({ authorized: () => allowed });
  const ticket = turn.final("next page");
  assert.ok(ticket);
  assert.equal(await ticket.result, "next page");
  assert.ok(turn.current(ticket));
  allowed = false;
  assert.equal(turn.current(ticket), false);
  allowed = true;
  assert.equal(turn.current(ticket), false);
  assert.ok(ticket.signal.aborted);
  assert.equal(turn.next(ticket), undefined);
});

test("a completed draft can only become actionable after a matching, authorized final", async () => {
  const { turn, calls } = setup();
  turn.draft(1, "scroll down");
  await flush();
  const ticket = turn.final("scroll down", () => false);
  assert.equal(ticket, undefined);
  assert.ok(calls[0].signal.aborted);
  assert.equal(turn.final("scroll down"), undefined);
});

test("a matching final reports a provider failure from an already settled draft", async () => {
  const pending = Promise.withResolvers<Plan>();
  const { turn } = setup({ draft: pending.promise });
  turn.draft(1, "scroll");
  await flush();
  const failure = new Error("provider unavailable");
  pending.reject(failure);
  await flush();
  const ticket = turn.final("scroll");
  assert.ok(ticket?.reused);
  await assert.rejects(ticket.result, failure);
  assert.equal(turn.current(ticket), false);
});
