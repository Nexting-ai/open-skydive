# Add voice and screen control to your existing agent

Turn this feature on for a task. Keep ordinary chat, model selection, memory, device permissions and the executor in your agent. When the task ends, retire its observations and outstanding work. No second agent, model or desktop client is required.

| Use | Lifetime | Responsibility |
| --- | --- | --- |
| [EmbeddedTurn](embedded.ts) | One utterance | Sample during speech, revise a draft and reuse a matching prediction after the final transcript. |
| [ActionJournal](action-journal.ts) | One authorized task | Keep a posted action and its eventual receipt together across interruptions. Your host stores the facts. |
| [ObservationQueue](observation-queue.md) | One shared view | Limit read-only predictions during screen changes and retire stale results immediately. |
| [Checkbox strategy](checkbox-strategy.md) | One verified group | Prepare a bounded set of related controls for later explicit commands. |

Try the [runnable correction example](example.ts) first. See [how to wire it to your agent](../docs/integrate.md) and [中文接入说明](../docs/integrate.zh-CN.md).

Copy the TypeScript files you need and the [MIT license](../LICENSE). They have no package dependencies. To run the [interruption example](action-journal.test.ts) and the rest of the tests locally, use Node 22.18 or later from the repository root.

```sh
node --experimental-strip-types Runtime/example.ts
node --test --experimental-strip-types Runtime/*.test.ts
```

## When someone speaks over an action

Suppose a user says “scroll down” and then “actually, go back up.” If the first action was still a plan, discard it. If the device already received the scroll, the next decision needs to know what happened. Interrupt the old turn immediately, let the new turn accept speech, and take a fresh decision frame after recording the result. Stop on a missing or ambiguous result.

This adapter sketch uses your existing agent and device. Create a new journal for each grant. A single action number is meaningful only within that grant. The device must enforce a finite receipt deadline, recheck permission, focus, any required confirmation and the target just before dispatch, then consume the action frame once.

```ts
import { ActionJournal } from "./action-journal.ts";
import { EmbeddedTurn } from "./embedded.ts";

function enable(agent, device, grant) {
  const actions = new ActionJournal();
  const allowed = () => !actions.blocked && device.stillGranted(grant);
  let turn;

  function onset() {
    turn?.interrupt();
    turn = new EmbeddedTurn({
      maxAgeMs: 500,
      maxDrafts: 2,
      authorized: allowed,
      async observe(signal) {
        if (actions.pending) await actions.pending;
        if (signal.aborted || !allowed()) throw Error("Observation cancelled");
        return device.observe(grant, signal);
      },
      trace: draft => ({ draft }),
      decide: ({ text, frame, signal }) =>
        agent.planOnly({ text, frame, signal, history: agent.recentReceipts(grant) }),
    });
    const current = turn;
    void current.sample().catch(() => current.interrupt());
    return current;
  }

  async function commit(current, text) {
    const ticket = current.final(text);
    if (!ticket) return;
    const plan = await ticket.result;
    if (!plan || !current.current(ticket)) return;
    const valid = () => current.current(ticket) && allowed();
    const reply = await actions.dispatch(
      id => device.checkAndActOnce(grant, id, plan, valid),
      (result, id) => {
        // Return "applied", "refused" (definitely no input), or "unknown".
        // Never use the current turn as the destination for a late receipt.
        agent.record(grant, id, result);
        return result.status;
      },
    );
    if (actions.blocked) return;
    if (reply.status === "applied" && valid()) agent.showFeedback(reply);
  }

  function end() {
    turn?.interrupt();
    actions.close();
    device.release(grant);
  }
  return { onset, commit, end };
}
```

- Keep callbacks bound to the turn returned by `onset()`. Reject delayed onsets and out-of-order speech at the boundary. Send each revision to `turn.draft(sequence, text)`, then call `commit(turn, finalText)` once. Use `turn.draft(sequence, text, false)` to cancel an ineligible partial. Typed requests can start their own turn.
- Keep drafts and background reviews read-only. A warm frame can save preparation time. Serialize reads of single-use device handles. Only a fresh, independently verified target can receive input. For a bounded follow-up after verified feedback, use [turn.next](embedded.test.ts) and apply the same checks again.
- On human takeover, stop, loss of permission or a change of account or device, call `end()` and clear any observation queue. Handle a rejected commit or unknown outcome by ending the task and checking the device state. Never retry automatically. Input already posted cannot be recalled.
- The host supplies speech recognition and authorized images. The modules coordinate transcript revisions and observations. They cannot give a text-only model native audio input or guarantee a response time. Every model request can consume quota, including a prediction that becomes stale.

For the [standalone Mac app](../README.md#quick-start), see [agent connections and audio options](../docs/live-agent.md).
