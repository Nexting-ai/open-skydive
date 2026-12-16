import assert from "node:assert/strict"
import test from "node:test"
import { setImmediate as tick } from "node:timers/promises"
import { ObservationQueue } from "./observation-queue.ts"

const limits = { intervalMs: 100, keepMs: 500, timeoutMs: 1000 }

test("a newer observation releases waiters but lets one read finish", async () => {
  const q = new ObservationQueue<number>(limits)
  const first = Promise.withResolvers<number>()
  let worker!: AbortSignal
  assert.ok(q.offer(1, signal => { worker = signal; return first.promise }, false, 0))
  const waiting = q.result(1)
  for (let i = 2; i <= 100; i++) {
    assert.equal(q.offer(i, async () => assert.fail(), false, i * 100), false)
    assert.equal(q.has(i), false)
  }
  assert.equal(await waiting, undefined)
  assert.equal(worker.aborted, false)
  first.resolve(7)
  await tick()
  assert.equal(await q.result(1), undefined)
  assert.equal(q.offer(99, async () => 99, false, 10200), false)
  assert.equal(q.has(100), false) // no detached upload on completion
  assert.ok(q.offer(100, async () => 100, false, 10300))
  assert.equal(await q.result(100), 100)
  assert.equal(q.offer(100, async () => 101, false, 10500), false)
})

test("a single priority pulse borrows at most one interval, even across resets", async () => {
  const q = new ObservationQueue<number>(limits)
  const starts: number[] = []
  for (let i = 0; i <= 500; i++) {
    if (q.offer(i, async () => i, i > 0, i)) {
      starts.push(i)
      assert.equal(await q.result(i), i)
      q.clear()
    }
  }
  assert.deepEqual(starts, [0, 1, 100, 200, 300, 400, 500])
})

test("invalid timings, invalid revisions and stale reads never enter the current slot", async () => {
  for (const value of [0, -1, 0.4, NaN, Infinity, 2 ** 31]) {
    assert.throws(() => new ObservationQueue({ ...limits, timeoutMs: value }), RangeError)
  }
  const q = new ObservationQueue<number>(limits)
  for (const value of [-1, 0.4, NaN, Infinity]) assert.equal(q.advance(value), false)
  assert.ok(q.offer(1, async () => 1, false, 0))
  await tick()
  const reading = q.result(1)
  q.advance(2)
  assert.equal(await reading, undefined)
  assert.equal(q.has(1), false)
  assert.equal(q.offer(1, async () => 3, true, 200), false)
})

test("clear retires the caller and cancels the transport even if that read became stale", async () => {
  for (const stale of [false, true]) {
    const q = new ObservationQueue<string>(limits)
    const first = Promise.withResolvers<string>()
    let old!: AbortSignal
    q.offer(1, signal => { old = signal; return first.promise }, false, 0)
    const waiting = q.result(1)
    if (stale) q.advance(2)
    q.clear()
    assert.equal(old.aborted, true)
    assert.equal(await waiting, undefined)
    q.offer(1, async () => "fresh", false, 100)
    first.resolve("old")
    await tick()
    assert.equal(await q.result(1), "fresh")
  }
})

test("a timeout cannot trap a waiter or revive a late answer", async t => {
  t.mock.timers.enable({ apis: ["setTimeout"] })
  const q = new ObservationQueue<number>({ ...limits, firstTimeoutMs: 2000 })
  const blocked = Promise.withResolvers<number>()
  let signal!: AbortSignal
  q.offer(1, value => { signal = value; return blocked.promise }, false, 0)
  const waiting = q.result(1)
  t.mock.timers.tick(1000)
  assert.equal(signal.aborted, false)
  t.mock.timers.tick(1000)
  assert.equal(signal.aborted, true)
  await assert.rejects(waiting, /timed out/)
  assert.equal(q.has(1), false)
  assert.equal(q.offer(1, async () => 1, false, 2000), false)
  q.offer(2, () => blocked.promise, false, 2000)
  t.mock.timers.tick(1000)
  assert.equal(q.has(2), false)
  assert.ok(q.offer(3, async () => 3, false, 3000))
  blocked.resolve(1)
  await tick()
  assert.equal(await q.result(3), 3)
})

test("failed reads and expired data do not silently refresh the same revision", async t => {
  const q = new ObservationQueue<number>(limits)
  let time = 1
  t.mock.method(performance, "now", () => time)
  q.offer(1, async () => { throw Error("unavailable") })
  await assert.rejects(q.result(1), /unavailable/)
  time += 200
  assert.equal(q.offer(1, async () => 1), false)
  q.offer(2, async () => 2)
  assert.equal(await q.result(2), 2)
  time += 500
  assert.equal(await q.result(2), undefined)
  assert.equal(q.offer(2, async () => 2), false)
})

test("a delayed timer cannot admit a reply after its deadline", async t => {
  const q = new ObservationQueue<number>(limits)
  let time = 0
  t.mock.method(performance, "now", () => time)
  const late = Promise.withResolvers<number>()
  q.offer(1, () => late.promise)
  const waiting = q.result(1)
  time += limits.timeoutMs
  late.resolve(7)
  await assert.rejects(waiting, /timed out/)
  assert.equal(q.has(1), false)
})

test("a priority sample retired before admission cannot expedite a different sample", async () => {
  const q = new ObservationQueue<number>(limits)
  const first = Promise.withResolvers<number>()
  assert.ok(q.offer(1, () => first.promise, false, 0))
  assert.equal(q.offer(2, async () => 2, true, 10), false)
  first.resolve(1)
  await tick()
  assert.equal(q.offer(3, async () => 3, false, 20), false)
  assert.ok(q.offer(3, async () => 3, false, 100))
  assert.equal(await q.result(3), 3)
})
