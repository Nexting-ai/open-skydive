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

// One instance per granted task, shared by all its speech turns. The device
// owns the transport timeout and the host owns the actual history.
export type Receipt = "applied" | "refused" | "unknown";

export class ActionJournal {
  private sequence = 0;
  private flight?: { done: Promise<void>; release: () => void };
  private stopped = false;
  private uncertain = false;

  /** Wait before taking the frame for a dependent decision. Then check
   * authorization again. A speech onset or stop need never wait for this. */
  get pending(): Promise<void> | undefined { return this.flight?.done; }
  get blocked(): boolean { return this.stopped || this.uncertain; }

  /** No queuing or retries. Check the ticket and device grant just before
   * posting. Settle synchronously into this task's history, even if a new
   * utterance interrupted the caller. A receipt never resurrects its turn. */
  async dispatch<T>(post: (actionId: number) => Promise<T>,
    settle: (reply: T, actionId: number) => Receipt): Promise<T> {
    if (this.blocked || this.flight) throw new Error("Action unavailable");
    const id = ++this.sequence;
    let release!: () => void;
    const done = new Promise<void>(resolve => { release = resolve; });
    this.flight = { done, release };
    try {
      const result = await post(id);
      if (!this.stopped) {
        const status = settle(result, id);
        if (status !== "applied" && status !== "refused") this.uncertain = true;
      }
      return result;
    } catch (error) {
      this.uncertain = true;
      throw error;
    } finally {
      this.flight = undefined;
      release();
    }
  }

  /** End the task before replacing its account, device or grant. Late
   * completions can no longer call the host's history writer. */
  close(): void {
    this.stopped = true;
    this.flight?.release();
    this.flight = undefined;
  }
}
