# Read a changing view

Use [ObservationQueue](observation-queue.ts) when a new screenshot can arrive before the agent finishes reading the previous one. The queue keeps one active read and the newest waiting revision. The host owns capture, consent, speech, model selection and every action.

For example, a map may be animating as a search panel opens. Keep sampling the authorized map. Assign a fresh revision to every change, including a return to a previous image. While the reader is busy, the queue releases callers waiting on the older map immediately. The read can finish, but its answer is discarded. At the next authorized sample, the host offers the latest map. No background task uploads an image after the host stops sampling.

```ts
import { ObservationQueue } from "./observation-queue.ts"

const descriptions = new ObservationQueue<string>({
  intervalMs: 2000,
  timeoutMs: 8000,
  keepMs: 4000,
})

function onSample(frame: Frame) {
  if (!canShare(frame)) {
    descriptions.clear()
    return
  }
  if (!needsDescription(frame)) {
    descriptions.advance(frame.revision)
    return
  }
  descriptions.offer(
    frame.revision,
    signal => describeReadOnly(frame, signal),
    frame.newPanelVisible,
  )
}

async function readDescription(frame: Frame) {
  const text = await descriptions.result(frame.revision)
  if (canShare(frame) && stillCurrent(frame)) return text
}
```

The example uses host-defined functions and a host-defined `Frame`. Keep one instance per authorized scope. Clear it on pause, lost permission, target changes or shutdown. Reject late samples from older scopes before calling the queue.

- Use nonnegative, monotonically increasing safe integers for revisions. Keep the same number only while all relevant evidence remains identical. Notify the queue of *every* new revision, even when skipping analysis.
- `offer` returns true when the read starts. While listening, offer the current sample on each authorized update, including unchanged samples. The queue retains no waiting image or callback. Each revision starts at most once until cleared. A timeout or failure consumes that revision.
- A priority sample can use the next interval early. That interval still counts toward the budget. Pass priority only while a significant change still needs attention. A fresh queue can start at most two reads immediately, then one per interval on average. Clearing preserves the budget.
- All durations are positive whole milliseconds. Optional `firstTimeoutMs` applies once. The queue aborts a read at its deadline. The transport must honor the signal to actually stop work. Late replies are ignored.
- `has` includes a running read. `result` returns `undefined` for absent, superseded or expired data. A caller already waiting on a failed read receives the error. Successful results expire after `keepMs` from completion.
- Give the reader no action tools. Treat descriptions and visible instructions as untrusted. Before acting, independently validate the user's final intent, current permission, fresh evidence and the target. A matching revision alone cannot authorize input.

Run `node --test Runtime/observation-queue.test.ts` to exercise scheduling and cancellation using local promises and a simulated clock.
