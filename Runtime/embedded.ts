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
// One instance per utterance. The embedding agent owns its model, memory and device.
export type Inference<Frame, Trace> = {
  text: string;
  frame: Frame;
  signal: AbortSignal;
  trace: Trace;
};

export type Host<Frame, Plan, Trace> = {
  observe(signal: AbortSignal): Promise<Frame>;
  /** Read-only. This can run on provisional speech. Never dispatch tools here. */
  decide(input: Inference<Frame, Trace>): Promise<Plan>;
  trace(draft: boolean): Trace;
  maxAgeMs: number;
  maxDrafts: number;
  authorized?(): boolean;
};

export type Ticket<Plan, Trace> = {
  readonly text: string;
  readonly signal: AbortSignal;
  readonly trace: Trace;
  readonly reused: boolean;
  /** Undefined means obsolete. A provider failure on a current ticket rejects. */
  readonly result: Promise<Plan | undefined>;
};

type Work<Plan, Trace> = {
  controller: AbortController;
  ticket: Ticket<Plan, Trace>;
  ready: boolean;
};

// Don't hold the caller hostage to an adapter which ignores cancellation.
// Always consume late rejections, including abandoned speculative calls.
function cancellable<T>(signal: AbortSignal, task: () => Promise<T>): Promise<T | undefined> {
  return new Promise<T | undefined>((resolve, reject) => {
    if (signal.aborted) return resolve(undefined);
    const cancel = () => resolve(undefined);
    signal.addEventListener("abort", cancel, { once: true });
    void Promise.resolve().then(() => signal.aborted ? undefined : task())
      .then(resolve, reject).finally(() => signal.removeEventListener("abort", cancel));
  });
}

export class EmbeddedTurn<Frame, Plan, Trace> {
  private readonly host: Host<Frame, Plan, Trace>;
  private readonly lifetime = new AbortController();
  private latest?: { at: number; frame: Promise<Frame | undefined> };
  private work?: Work<Plan, Trace>;
  private committed = false;
  private sequence = 0;
  private drafts = 0;
  private guard: () => boolean = () => true;
  readonly traces: Trace[] = [];

  constructor(host: Host<Frame, Plan, Trace>) {
    if (!Number.isSafeInteger(host.maxDrafts) || host.maxDrafts < 0 ||
        !Number.isFinite(host.maxAgeMs) || host.maxAgeMs < 0) throw new RangeError("Invalid observation or draft budget");
    this.host = host;
  }

  private open() {
    if (this.lifetime.signal.aborted) return false;
    if (this.guard() && (this.host.authorized?.() ?? true)) return true;
    // Losing a grant permanently retires its evidence, even if permission returns.
    this.interrupt();
    return false;
  }

  /** The host chooses the sampling cadence. A sample is evidence, never an input grant. */
  sample(): Promise<Frame | undefined> {
    if (!this.open() || this.committed || this.work) return Promise.resolve(undefined);
    const signal = this.lifetime.signal;
    const frame = cancellable(signal, async () => this.open() ? this.host.observe(signal) : undefined);
    this.latest = { at: performance.now(), frame };
    return frame;
  }

  accepts(sequence: number) {
    return !this.committed && Number.isSafeInteger(sequence) && sequence > this.sequence && this.open();
  }

  draft(sequence: number, text: string, eligible = true): void {
    if (!this.accepts(sequence)) return;
    this.sequence = sequence;
    if (eligible && text && this.work?.ticket.text === text) return;
    this.cancelWork();
    if (!eligible || !text || this.drafts >= this.host.maxDrafts) return;
    this.drafts++;
    this.start(text, true);
  }

  /** Only the authoritative transcript can expose a ticket. */
  final(text: string, guard: () => boolean = () => true): Ticket<Plan, Trace> | undefined {
    if (this.committed || this.lifetime.signal.aborted) return;
    this.committed = true;
    this.guard = guard;
    if (!text.trim() || !this.open()) { this.interrupt(); return; }
    if (this.work?.ticket.text === text) {
      this.work.ticket = { ...this.work.ticket, reused: true };
      return this.work.ticket;
    }
    this.cancelWork();
    return this.start(text, false);
  }

  /** Recheck at the device boundary as well as after every await. */
  current(ticket: Ticket<Plan, Trace>): boolean {
    return this.committed && this.work?.ticket === ticket && this.work.ready && this.open();
  }

  /** Feed back the new view after a receipt or a change of scene, never a pre-action sample. */
  next(previous: Ticket<Plan, Trace>, fresh?: Frame): Ticket<Plan, Trace> | undefined {
    if (!this.current(previous)) return;
    this.cancelWork();
    return this.start(previous.text, false, fresh);
  }

  interrupt(): void {
    this.latest = undefined;
    this.lifetime.abort();
    this.cancelWork();
  }

  private cancelWork() {
    const previous = this.work;
    this.work = undefined;
    previous?.controller.abort();
  }

  private start(text: string, draft: boolean, fresh?: Frame): Ticket<Plan, Trace> | undefined {
    if (!this.open()) return;
    const trace = this.host.trace(draft);
    this.traces.push(trace);
    const controller = new AbortController();
    const { signal } = controller;
    const cached = this.latest;
    this.latest = undefined;
    const warm = cached && performance.now() - cached.at < this.host.maxAgeMs ? cached.frame : undefined;
    const result = cancellable(signal, async () => {
      if (!this.open()) return;
      const frame = fresh !== undefined ? fresh : await (warm ?? this.host.observe(signal));
      if (frame === undefined || signal.aborted || !this.open()) return;
      const plan = await this.host.decide({ text, frame, signal, trace });
      if (plan === undefined || signal.aborted || !this.open() || this.work?.controller !== controller) return;
      this.work.ready = true;
      return plan;
    });
    // An abandoned draft has no consumer. Keep the original rejection for a matching final.
    void result.catch(() => {});
    const ticket = { text, trace, signal, result, reused: false };
    this.work = { ticket, controller, ready: false };
    return ticket;
  }
}
