# Embed voice turns in your agent

If you own the agent's event loop, use [embedded.ts](embedded.ts) inside it. Your agent keeps its session, model, device permissions and action log. There is no client to launch, account to link, or second model. The host supplies speech events, observations, a read-only planning function, and a guarded executor.

Copy `embedded.ts` and the [MIT license](../LICENSE) into your TypeScript project. This experimental module has no package dependencies. Run the [examples and tests](embedded.test.ts) from the repository root with Node 22.18 or later.

```sh
node --test --experimental-strip-types Runtime/embedded.test.ts
```

For repeated, explicit checkbox commands in one view, the optional [checkbox strategy](checkbox-strategy.md) lets the model name safe peers in advance. Each change still needs its own final command and a verified result.

## Event flow

The following adapter sketch uses your existing `agent` and `device` objects. Create one turn on speech onset. Give typed instructions their own turn. Preserve the latest revision counter across pause and resume. Drop late events at the boundary, including a delayed onset with an old revision.

```ts
import { EmbeddedTurn } from "./embedded.ts";

function begin(agent, device, grant) {
  const turn = new EmbeddedTurn({
    maxAgeMs: 500,
    maxDrafts: 2,
    authorized: () => device.stillGranted(grant),
    observe: signal => device.observe(grant, signal),
    trace: draft => ({ draft }),
    decide: ({ text, frame, signal }) =>
      agent.planOnly({ text, frame, signal, history: agent.recentReceipts() }),
  });
  void turn.sample().catch(() => turn.interrupt());
  return turn;
}

// In the speech callbacks, close over this particular turn.
const turn = begin(agent, device, grant);
turn.draft(1, "scroll down");
turn.draft(2, "scroll up");
const ticket = turn.final("scroll up");
if (ticket) {
  const plan = await ticket.result;
  if (plan && turn.current(ticket)) {
    const receipt = await device.checkAndActOnce(grant, plan, () => turn.current(ticket));
    agent.record(receipt);
    if (receipt.verified && plan.observeAgain) {
      const next = turn.next(ticket);
      // Await next.result and reapply the same checks with a bounded step budget.
    }
  }
}
```

- On new speech, a stop, grant loss, manual takeover, or a session change, call `turn.interrupt()` synchronously **before** starting a replacement. An obsolete pending result resolves to `undefined` even if the provider ignores abort. A completed promise can still hold a plan, so always check the ticket again at dispatch. Already sent input cannot be recalled.
- Drafts must be side-effect free. No tool executions, outgoing messages or writes to conversation history. Identical text reuses work. A correction invalidates it even when the speculation budget is exhausted. Use `draft(sequence, text, false)` for an ineligible partial. A final is single use. Reject a failed or incomplete model response.
- A warmed frame saves preparation time. Only use it as model input. Serialize device reads, validate the action and focus against fresh evidence, enforce permissions and consume the action frame once. The host supplies these guarantees. Stop on an uncertain receipt. Never replay it.
- Feedback uses a new observation and your agent's updated history. `next(ticket, freshFrame)` can also accept a frame already captured during validation. It retires the old ticket. Use only after a verified step or a pre-dispatch scene change.
- The module handles transcript revisions and observations. It does not supply ASR, parse raw audio, install a desktop driver or stream hidden model state. Each distinct prediction can consume model quota. This test suite measures control flow, not end-of-speech latency.
