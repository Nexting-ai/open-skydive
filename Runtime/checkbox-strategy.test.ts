// SPDX-License-Identifier: MIT
import assert from "node:assert/strict";
import { test } from "node:test";
import { afterCheck, nominations, preparedCheck, type Check } from "./checkbox-strategy.ts";

const initial: Check = ["on", 1];
const peer: Check = ["on", 2];
const first = { scope: 7, expected: "A=1,B=0,C=0" };
const second = { scope: 7, expected: "A=1,B=1,C=0" };
const start = 100;

function arm() {
  const lease = afterCheck("verified", initial, first, [1, 2, 3], undefined, start);
  assert.ok(lease);
  return lease;
}

test("a proposal lists two to sixteen eligible targets including the first action", () => {
  const eligible = (id: number) => id <= 16;
  assert.deepEqual(nominations(["prepare", "on", 2, 1], initial, eligible), [2, 1]);
  const ids = Array.from({ length: 16 }, (_, i) => i + 1);
  assert.deepEqual(nominations(["prepare", "off", ...ids], ["off", 1], eligible), ids);
  assert.equal(nominations(["prepare", "on", ...ids, 17], initial, () => true), undefined);
});

test("reject malformed proposals, a different direction and missing or duplicate targets", () => {
  for (const raw of [
    null, "prepare", { prepare: [1, 2] }, ["on", 1, 2], ["prepare", "off", 1, 2],
    ["prepare", "on", 1], ["prepare", "on", 2, 3], ["prepare", "on", 1, 2, 2],
    ["prepare", "on", 1, 2, ["on", 3]],
  ]) {
    assert.equal(nominations(raw, initial, () => true), undefined, JSON.stringify(raw));
  }
  for (const id of [0, -1, 1.5, 2 ** 53, NaN, Infinity, "2", false, null, undefined, [2]]) {
    assert.equal(nominations(["prepare", "on", 1, id], initial, () => true), undefined);
  }
});

test("a missing array slot cannot designate a target", () => {
  const raw = ["prepare", "on", 1, 2];
  raw.length++;
  assert.equal(nominations(raw, initial, () => true), undefined);
});

test("the host can veto a whole proposal for an ambiguous name or an unknown control", () => {
  const labels = ["A", "B", "B", "C"];
  const unique = (id: number) => labels.filter(label => label === labels[id - 1]).length === 1;
  assert.deepEqual(nominations(["prepare", "on", 1, 4], initial, unique), [1, 4]);
  assert.equal(nominations(["prepare", "on", 1, 2], initial, unique), undefined);
  assert.equal(nominations(["prepare", "on", 1, 5], initial, unique), undefined);
});

test("only a verified receipt for a nominated target can start or advance a lease", () => {
  const lease = arm();
  for (const receipt of ["unknown", "rejected", "delivered", "unchanged", ""]) {
    assert.equal(afterCheck(receipt, initial, first, [1, 2], undefined, start), undefined);
    assert.equal(afterCheck(receipt, peer, second, lease.targets, lease, start + 1), undefined);
  }
  assert.equal(afterCheck("verified", initial, first, [2, 3], undefined, start), undefined);
});

test("a prepared check requires the same scope, expected state, direction and a nominated target", () => {
  const lease = arm();
  assert.ok(preparedCheck(lease, peer, first, start + 1));
  assert.equal(preparedCheck(lease, peer, { ...first, scope: 8 }, start + 1), false);
  assert.equal(preparedCheck(lease, peer, second, start + 1), false);
  assert.equal(preparedCheck(lease, ["off", 2], first, start + 1), false);
  assert.equal(preparedCheck(lease, ["on", 4], first, start + 1), false);
  const unchecked = { scope: 7, expected: "A=0,B=1,C=0" };
  const off = afterCheck("verified", ["off", 1], unchecked, [1, 2], undefined, start);
  assert.ok(off);
  assert.ok(preparedCheck(off, ["off", 2], unchecked, start + 1));
  assert.equal(preparedCheck(off, peer, unchecked, start + 1), false);
});

test("the lease snapshots its targets and rejects replacement lists, scope and direction changes", () => {
  const ids = [1, 2];
  const lease = afterCheck("verified", initial, first, ids, undefined, start);
  assert.ok(lease);
  ids.push(3);
  assert.deepEqual(lease.targets, [1, 2]);
  assert.ok(Object.isFrozen(lease) && Object.isFrozen(lease.targets));
  assert.equal(afterCheck("verified", peer, second, [...lease.targets], lease, start + 1), undefined);
  assert.equal(afterCheck("verified", peer, { ...second, scope: 8 }, lease.targets, lease, start + 1), undefined);
  assert.equal(afterCheck("verified", ["off", 2], second, lease.targets, lease, start + 1), undefined);
});

test("verified feedback advances the expected state without extending the 45-second deadline", () => {
  const lease = arm();
  const deadline = start + 45_000;
  assert.equal(lease.expires, deadline);
  const next = afterCheck("verified", peer, second, lease.targets, lease, deadline - 2);
  assert.ok(next);
  assert.equal(next.expires, deadline);
  assert.equal(preparedCheck(next, ["on", 3], first, deadline - 1), false);
  assert.ok(preparedCheck(next, ["on", 3], second, deadline - 1));
  for (const now of [deadline, deadline + 1]) {
    assert.equal(preparedCheck(next, ["on", 3], second, now), false);
    assert.equal(afterCheck("verified", peer, second, lease.targets, lease, now), undefined);
  }
});

test("non-finite clock readings cannot authorize a check", () => {
  const lease = arm();
  for (const now of [NaN, Infinity, -Infinity]) {
    assert.equal(afterCheck("verified", initial, first, [1, 2], undefined, now), undefined);
    assert.equal(preparedCheck(lease, peer, first, now), false);
  }
});

test("the host cannot start with invalid state, a malformed group or a clock before the grant", () => {
  for (const targets of [[1], [1, 1], [1, 0], [1, 1.5], [1, NaN]]) {
    assert.equal(afterCheck("verified", initial, first, targets), undefined);
  }
  assert.equal(afterCheck("verified", initial, { ...first, expected: "" }, [1, 2]), undefined);
  assert.equal(afterCheck("verified", initial, { ...first, scope: NaN }, [1, 2]), undefined);
  const lease = arm();
  assert.equal(preparedCheck(lease, peer, first, start - 1), false);
  assert.equal(afterCheck("verified", peer, second, lease.targets, lease, start - 1), undefined);
});
