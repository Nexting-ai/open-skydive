/*!
MIT License

Copyright (c) 2026 OpenSkydive contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
// Coalesce a stream of read-only observations. The host supplies each fresh
// sample and owns the permission check. Finishing a read never starts another.
type Options = {
  intervalMs: number;
  timeoutMs: number;
  firstTimeoutMs?: number;
  keepMs: number;
};

type Slot<T> = {
  controller: AbortController;
  timer: ReturnType<typeof setTimeout>;
  result: Promise<T | undefined>;
  settle(value: T | undefined): void;
  fail(error: unknown): void;
  expires: number;
};

export class ObservationQueue<T> {
  private readonly options: Options;
  private revision = -1;
  private submitted = -1;
  private running?: Slot<T>;
  private visible?: Slot<T>;
  private next = -Infinity;
  private cold = true;

  constructor(options: Options) {
    for (const ms of [options.intervalMs, options.timeoutMs, options.firstTimeoutMs ?? options.timeoutMs, options.keepMs]) {
      if (!Number.isSafeInteger(ms) || ms < 1 || ms > 0x7fffffff) throw RangeError("Invalid timing");
    }
    this.options = { ...options };
  }

  // Call even for samples that cannot be submitted. Revoke the old result
  // and wake its waiters immediately without starving the read-only worker.
  advance(revision: number) {
    if (!Number.isSafeInteger(revision) || revision < 0 || revision < this.revision) return false;
    if (revision !== this.revision) {
      this.revision = revision;
      this.retire();
    }
    return true;
  }

  private retire() {
    const slot = this.visible;
    if (!slot) return;
    this.visible = undefined;
    if (slot !== this.running) clearTimeout(slot.timer);
    slot.settle(undefined);
  }

  // Only the newest waiting revision is retained. Pass a read of the latest
  // snapshot on each authorized pulse. A priority read can borrow one future
  // interval, with that debt carried into later admissions.
  offer(revision: number, read: (signal: AbortSignal) => Promise<T>, priority = false, now = performance.now()) {
    if (!this.advance(revision) || revision === this.submitted || !Number.isFinite(now)) return false;
    const interval = this.options.intervalMs;
    if (this.running || now < this.next - (priority ? interval : 0)) return false;
    this.next = Math.max(now, this.next) + interval;
    this.submitted = revision;
    const limit = this.cold ? this.options.firstTimeoutMs ?? this.options.timeoutMs : this.options.timeoutMs;
    this.cold = false;

    let settle!: Slot<T>["settle"], fail!: Slot<T>["fail"];
    const result = new Promise<T | undefined>((resolve, reject) => { settle = resolve; fail = reject; });
    // Background reads can finish without anyone waiting for them.
    void result.catch(() => {});
    const slot: Slot<T> = {
      controller: new AbortController(), result, settle, fail, expires: performance.now() + limit,
      timer: setTimeout(() => this.expire(slot), limit),
    };
    this.visible = this.running = slot;
    void this.run(slot, read);
    return true;
  }

  private async run(slot: Slot<T>, read: (signal: AbortSignal) => Promise<T>) {
    try {
      const value = await read(slot.controller.signal);
      if (slot !== this.running) return;
      if (performance.now() >= slot.expires) return this.expire(slot);
      clearTimeout(slot.timer);
      this.running = undefined;
      if (slot !== this.visible) return;
      slot.expires = performance.now() + this.options.keepMs;
      slot.timer = setTimeout(() => { if (slot === this.visible) this.retire(); }, this.options.keepMs);
      const timer = slot.timer as ReturnType<typeof setTimeout> & { unref?(): void };
      timer.unref?.();
      slot.settle(value);
    } catch (error) {
      clearTimeout(slot.timer);
      if (slot === this.running) this.running = undefined;
      if (slot === this.visible) {
        this.visible = undefined;
        slot.fail(error);
      }
    }
  }

  private expire(slot: Slot<T>) {
    if (slot !== this.running) return;
    clearTimeout(slot.timer);
    this.running = undefined;
    if (slot === this.visible) {
      this.visible = undefined;
      slot.fail(Error("Observation timed out"));
    }
    slot.controller.abort();
  }

  has(revision: number) {
    if (this.running && performance.now() >= this.running.expires) this.expire(this.running);
    if (this.visible && performance.now() >= this.visible.expires) this.retire();
    return revision === this.revision && !!this.visible;
  }

  async result(revision: number) {
    const slot = this.visible;
    if (!slot || !this.has(revision)) return;
    const value = await slot.result;
    if (slot === this.visible && this.has(revision)) return value;
  }

  // Stop, pause or change of scope. A late reply cannot affect a new sample
  // even if the transport ignores cancellation and revision numbers restart.
  clear() {
    const slot = this.running;
    this.revision = this.submitted = -1;
    this.retire();
    this.running = undefined;
    if (slot) {
      clearTimeout(slot.timer);
      slot.controller.abort();
    }
  }
}
