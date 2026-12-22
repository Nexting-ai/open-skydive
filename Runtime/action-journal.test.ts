// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import { test } from "node:test";
import { setImmediate as flush } from "node:timers/promises";
import { ActionJournal } from "./action-journal.ts";
import { EmbeddedTurn } from "./embedded.ts";

test("new speech interrupts the intent, preserves the receipt and uses a fresh observation", async () => {
  const task = new ActionJournal();
  const history: string[] = [];
  const plans: string[] = [];
  const receipt = Promise.withResolvers<string>();
  let observations = 0;
  const start = () => new EmbeddedTurn<number, string, boolean>({
    maxDrafts: 2, maxAgeMs: 500, trace: draft => draft,
    async observe(signal) {
      if (task.pending) await task.pending;
      if (signal.aborted || task.blocked) throw Error("Interrupted");
      return ++observations;
    },
    async decide({ text, frame }) {
      plans.push([frame, text, ...history].join("/"));
      return text;
    },
  });

  const first = start();
  const ticket = first.final("down")!;
  assert.equal(await ticket.result, "down");
  assert.ok(first.current(ticket));
  const posted = task.dispatch(() => receipt.promise, (fact, id) => {
    history.push(id + ":" + fact);
    return "applied";
  });
  first.interrupt();
  const second = start();
  second.draft(1, "further");
  await flush();
  second.draft(2, "back up");
  const correction = second.final("back up")!;
  assert.equal(observations, 1);
  assert.deepEqual(plans, ["1/down"]);
  receipt.resolve("scrolled down");
  await posted;
  assert.equal(first.next(ticket), undefined);
  assert.equal(await correction.result, "back up");
  assert.deepEqual(plans, ["1/down", "2/back up/1:scrolled down"]);
});

test("one post at a time, including synchronous reentry, and no implicit retries", async () => {
  const task = new ActionJournal();
  const ids: number[] = [];
  const send = (id: number) => { ids.push(id); return Promise.resolve(id); };
  await task.dispatch(async id => {
    await assert.rejects(task.dispatch(send, () => "applied"), /unavailable/);
    return send(id);
  }, () => "refused");
  assert.equal(await task.dispatch(send, () => "applied"), 2);
  assert.deepEqual(ids, [1, 2]);
});

for (const failure of ["timeout", "unknown", "writer"]) {
  test(failure + " closes the action path before the next observation", async () => {
    const task = new ActionJournal();
    const first = task.dispatch(async () => {
      if (failure === "timeout") throw Error("timeout");
      return "unexpected result";
    }, () => {
      if (failure === "writer") throw Error("writer");
      return "unknown";
    });
    await task.pending;
    assert.ok(task.blocked);
    if (failure === "unknown") await first;
    else await assert.rejects(first, new RegExp(failure));
    let calls = 0;
    await assert.rejects(task.dispatch(async () => ++calls, () => "applied"), /unavailable/);
    assert.equal(calls, 0);
  });
}

test("changing accounts releases waiters and isolates a late response, even with the same action id", async () => {
  const old = new ActionJournal();
  const late = Promise.withResolvers<void>();
  const history: number[] = [];
  const posted = old.dispatch(() => late.promise, () => { history.push(-1); return "applied"; });
  const waiting = old.pending;
  old.close();
  await waiting;
  assert.ok(old.blocked);
  const next = new ActionJournal();
  await next.dispatch(async id => id, (_, id) => { history.push(id); return "applied"; });
  late.resolve();
  await posted;
  assert.deepEqual(history, [1]);
});
