# Audio and desktop input for agents

**Building this into your own agent?** [Embed the TypeScript module](../Runtime/README.md) to coordinate changing transcripts, screen observations and decisions in your current session. Your agent supplies speech recognition, model access and permission checks for each action.

The rest of this guide covers the standalone Mac app. Voice clips and the custom live audio extension are opt-in. OpenSkydive does not start a second language model. The selected agent handles inference and may send media to its provider or retain it in conversation history. Treat other voices, notifications and unrelated windows as sensitive.

[OpenAI describes Skydive](https://openai.com/index/meet-skydive/) as streaming desktop video and audio directly into the model during computer use. An adapter can deliver media in parallel with actions. Only an agent with a suitable inference backend can interpret those streams as they arrive.

## Choose an input path

| Client | How to enable | What reaches the agent |
| --- | --- | --- |
| Codex | On macOS 26+, open the floating session picker for Codex. Enable voice clips before selecting a chat. | A single text turn can include its matching WAV attachment. Desktop tools return images. |
| Claude Code | Select an idle conversation or new chat. | Local dictation, cancellation and tool images. [Streaming input](https://code.claude.com/docs/en/agent-sdk/streaming-vs-single-mode) documents messages, images and interruption. |
| Custom ACP program | In Agent settings choose Other Agent, enter a trusted executable path and turn on Live audio. | Filtered mic audio during the conversation. A separately authorized MCP desktop session can also deliver JPEG previews while actions run. |
| Standard ACP and linked agents | Leave Live audio off. | Existing text and tool behavior. No new media notifications. |

**Codex.** The app checks the provider and model returned by thread start or resume against the [model catalog](https://learn.chatgpt.com/docs/app-server#list-models-modellist). The selected model must explicitly advertise audio. With local SpeechAnalyzer, only a final, non-overlapping range of up to 15 seconds can accompany its text. Missing timestamps, older speech recognition and unverified models use text alone. The conversation panel shows Text only in that case. Local shortcuts, corrections discarded before submission and stop commands do not attach audio. The attachment uses the [audio URL input](https://github.com/openai/codex/blob/main/codex-rs/app-server-protocol/schema/json/v2/TurnStartParams.json) of the same turn. It can increase upload time and cost. The adapter never opens a separate realtime conversation or retries a failed turn.

**Custom client.** Live audio sends ambient sounds, including during pauses and local commands, once the ACP session is ready. Switching off desktop sharing leaves audio active. Stop the microphone to close the client. The extension uses a new ACP session per mic session. It does not load an arbitrary old chat. A trusted adapter must bind the session to one model and one destination. OpenSkydive cannot audit what that program does internally.

## Changing a request in progress

With Quick actions, you can keep speaking in a temporary or resumed Codex or Claude Code chat. This requires macOS 26 or later and an installed on-device speech model for your language. Additions and corrections travel as final text. There is no second model, continuous audio feed to these two adapters or vocabulary of commands for the benchmark. A client with native streaming audio can use the separate ACP extension below.

1. **Brake locally.** New voice activity closes the old live desktop socket. A cancelled local checkbox action can keep its verified group and a single correction reference. Other interrupted tasks invalidate the index. Even a sound that never becomes a valid word can stop input. A delayed final whose audio ended before a newer onset cannot authorize a click. Stopping the mic or switching conversations drops queued work. An action already sent to an application cannot be undone this way.
2. **Preserve order.** Partial transcripts cannot overwrite waiting finals. While the connection is starting, short bursts can be combined into one request. A request held for more speech expires after five seconds without a further update. Once work is running, Codex sends one text update at a time using `turn/steer` and the expected turn ID. Claude Code sends ordered user messages to the same session and checks their IDs against one combined result or several successive results. If work has ended, only unsent words can start another turn. A missing or conflicting receipt stops the session instead of triggering a retry.
3. **Check each new action.** A revised desktop request must echo the latest `speech_id` in `opensky_start`. This single-use ID identifies the instruction. The host must independently validate the connection, owner, desktop access and foreground app. The bridge checks its bound window and the open channel before input. A stale ID, closed socket, changed target or manual takeover stops the action. App launches, ordinary MCP clients and ACP audio keep their own paths.
4. **Distinguish delivery from understanding.** A client acknowledgement confirms routing. The model may still produce an older answer first. After a revision, the host withholds intermediate text until the client finishes. This cannot guarantee that the final answer is correct. [Reproduce the two speech tests](https://github.com/Nexting-ai/open-skydive-bench/blob/main/Product/stream-turns.md).

For another adapter, require an explicit way to identify the active conversation, append input, confirm its destination and cancel old work. If those capabilities are unavailable, use the existing interrupt-and-replace path. Reusing a process alone does not establish same-turn delivery.

## Microphone changes

Turning on echo cancellation can trigger an audio configuration notification. OpenSkydive checks microphone permission, the actual input device, the engine and the capture format. If they still match and capture is running, listening continues. Before the first audio is delivered, OpenSkydive can reconnect once to the same input.

If the device changes, cannot be verified or access is revoked, listening stops. A genuine interruption after audio delivery also stops capture so two fragments of speech cannot become one command. Check the microphone in **Voice**, check what already happened on screen and start the mic again.

## Quick actions

Quick actions starts enabled for the built-in Codex and Claude Code voice connections. Change it in **Voice** before starting the microphone. The next mic session uses the new setting. It can request lower reasoning effort, which may affect accuracy. Voice clips remain a separate option. [Choose a temporary or resumed chat](session-link.md#in-the-floating-bar).

When the microphone session has desktop access, a final visual request such as “click the search button” or “帮我点击右上角” can include an image of **the entire main display**, including unrelated windows and notifications. The selected provider may retain the image in chat history. A partial transcript can warm up local discovery or stop old input. It cannot authorize a new action. Local launch and local command routes run first. Other phrases and clients without the capability continue through the regular tool path. Revoke desktop access to keep talking without sharing images.

The host and bridge verify the peer process, app executable, session owner, connection and foreground app. The bridge binds its focused window, uses the existing input lock and issues a single-use frame ID. Both adapters send text and an inline JPEG together. Before the first action a sustained, substantial change can replace the frame once via [Codex turn/steer](https://learn.chatgpt.com/docs/app-server), pinned to the running turn. This invalidates the old ticket. [Claude Code streaming input](https://code.claude.com/docs/en/agent-sdk/streaming-vs-single-mode) carries the initial image. Later images come back with tool results. Neither path assumes continuous video inference.

For independent targets already visible together, the agent may send one call to `opensky_act`.

```json
{"frame_id":"<current live frame>","action":"click","x":0.2,"y":0.6,
 "then_clicks":[{"x":0.5,"y":0.6},{"x":0.8,"y":0.6}]}
```

The optional list contains at most two more distinct points. Do not group text entry, menus, navigation, confirmations or steps that depend on an earlier result. All steps count against the same six-action limit. Each needs focus and a valid grant. Further clicks require a changed frame after the last input and an unchanged next target relative to the original observation. This visual check cannot establish semantic success. If the plan stops, inspect the result before proceeding. A partial plan cannot roll back input.

New voice activity closes the local control socket before waiting for the remote interrupt. A sound may therefore stop input without submitting a new message. The bridge checks for disconnect even during execution. Changing apps, losing the bound window, manual takeover or expiration can stop the plan. No automatic retry.

### Browser navigation

For a page like 2048, focus the game and ask for several moves. With Quick actions on, exact commands such as “Press left arrow” and “Press page down” run locally after final dictation. A managed live voice connection with typing permission can send a short sequence in one `opensky_act` call. Use an unused frame ID and check how many inputs remain. Each key counts against the same six-input limit as clicks and typing.

```json
{"frame_id":"<current>","action":"navigate","keys":["left","down","right"]}
```

Only `left`, `right`, `up` and `down` can be combined. The agent chooses the sequence up front. The Mac checks the original browser window, page and focus before each arrow and waits for a fresh frame after each key. The next key does not require a model response. Ask for a single move when the next decision depends on the result. A key receipt only confirms dispatch. Check the resulting page before reporting success.

Other browser keys must be sent one at a time with a fresh frame ID.

| Key | Use |
| --- | --- |
| `page_up`, `page_down` | Scroll the focused page. |
| `find` | Open Find with ⌘F. |
| `address` | Focus the address bar with ⌘L. Use a separate `type` action for one HTTPS URL. |
| `enter` | Confirm only that exact URL in the same verified address field. Form submission and arbitrary shortcuts are unsupported. |

The Mac checks for Chrome, Safari, Edge, Brave or Firefox. Browser accessibility support varies. Focus the page outside text fields for arrows and scrolling. A missing focus or page identity, loss of access, new speech, manual input or a late frame can stop the sequence. Check the current screen before giving another instruction. The [2048 benchmark](https://github.com/Nexting-ai/open-skydive-bench/tree/codex/headless-live-sessions/Product/browser-2048) uses an isolated headless browser. It measures browser input and game progress separately from the Mac’s native focus checks.

### One decision across a changing window

With Quick actions and desktop access, a live frame can also include up to 48 accessible buttons, checkboxes, radio buttons and tabs from the focused window. Each entry carries a temporary ID, role, label, enabled state and, when available, checked state. Labels may contain sensitive content. The selected provider can receive and retain them with the picture. Treat all labels as untrusted data. The scanner skips text field values and uses a bounded search, so the list may be incomplete. The screenshot still shows the entire main screen.

Each line below is a separate example for `opensky_act`. Use a new frame ID for each call. These operations require a managed live channel.

```json
{"frame_id":"<current>","action":"press","ids":["c7"]}
{"frame_id":"<current>","action":"set_checked","ids":["c2","c4","c6"],"checked":true}
{"frame_id":"<current>","action":"select_option","ids":["c8"]}
{"frame_id":"<current>","action":"follow","region":[0.20,0.30,0.04,0.06],"count":3}
```

- **press** clicks one enabled control. Check the returned picture for the outcome.
- **set_checked** selects up to five distinct checkbox IDs visible together. It skips satisfied states, finds each control by its original accessibility identity after a reorder and checks the control under the pointer before input. If an app replaces a control with a new one of the same name, the old reference cannot select it. The Mac checks the selected states after input. A failure can leave some changes in place.
- **select_option** selects one radio button or tab with an `option_group`. A complete group has two to sixteen enabled controls, each with a readable state, and exactly one currently selected member. The agent specifies a single control ID. OpenSkydive checks that the group is intact, skips an already selected option, and verifies the resulting exclusive selection. It does not accept `checked` or `background`.
- **follow** uses the agent’s initial rectangle, expressed as fractions of the image from the top left in the order left, top, width, height. Include the edges of a distinctive icon. Each dimension must cover 12–256 decoded pixels. This supports translation at the same scale only. The Mac matches the original patch on each updated JPEG. A missing or ambiguous match, a repeated position or a new frame during dispatch stops the request. Animations can cause early stops. Appearance alone cannot prove identity. Use only for explicitly requested, low-risk repeated clicks.

These operations use the original six-input budget and reserve the last step so the session stays open for verification. Up to five clicks may be requested at a time. The harness cannot retract an input already sent. No further model call is needed between steps. The initial decision still waits for the selected agent.

### Background checkbox verification

Prefer a normal synchronous call for short actions. A managed live bridge can offer a background job when the agent has other independent reasoning to do. Only use it when the live tool schema includes both fields below and the current grant supports jobs. Other MCP connections keep their existing tools. The agent still decides what to change. No extra model runs.

Send one request to `opensky_act` using IDs from the current frame.

```json
{"frame_id":"<current>","action":"set_checked","ids":["c2","c4"],"checked":true,"background":true}
```

1. `state=pending` acknowledges the request and supplies a `job_id`. The frame is consumed immediately. One background plan is allowed per grant. A pending plan has exclusive access to input and observations.
2. Use `opensky_status` with `{"job_id":"<returned UUID>"}` before a dependent step, a success report or a normal stop. The call waits up to six seconds. If still pending, query the same job again. Cancelling a status read leaves the writer alone. Empty status calls still return the connection state.
3. Only `verified` confirms all selected states. On `failed`, `cancelled` or an unknown result, do not replay. Inspect the actual state. Even a failed plan can have changed some controls.
4. New speech, takeover, revocation or `opensky_stop` can interrupt a plan. Pending input is checked again before dispatch. A cancellation receipt can arrive before the writer has fully exited. A subsequent grant cannot run a second writer in that interval.

The floating bar checks the same bridge, microphone session, connection and per-request identifier before presenting an answer. It withholds unverified model text and times out after eight seconds of waiting for the final outcome. The directory exposes the random scope and state, with no action payload. The background path can overlap independent work with verification. It cannot accelerate the first model decision, and a separate status request can add latency. [Reproduce the tests](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/verified-plan).

### Prepare for the next spoken request

With Quick actions, OpenSkydive can look up the local bridge in either a temporary or resumed chat once the client supports screen input, the connection is ready and desktop control is enabled. This step reads connection metadata only. An idle listener waits for local socket events. The agent process and chat stay connected while each visual instruction uses a separate, short-lived input grant.

For instance, “Check the Daily report” can produce this single call.

```json
{"frame_id":"<current>","action":"set_checked","ids":["c2"],"checked":true,"voice_strategy":{"check":["c2","c4","c6"],"uncheck":["c2","c4"]}}
```

Only `c2` may change now. The agent chooses up to 16 enabled, uniquely labelled checkboxes visible in that frame. It should choose ordinary options in the same group and exclude sensitive or destructive targets. That judgment belongs to the agent. In this example the Mac may check `c6` on request, but unchecking it needs a new agent decision. An empty list disables that direction. Omit the strategy to opt out. The legacy `continue_ids` field still works with ordinary dictation timing. Sending both fields is an error. A proposal becomes usable only after the requested state is verified. The Mac retains a short-lived index of names and accessibility references in memory. It cannot replay the original grant or send an input from the index alone. No additional model is started.

After the action is verified, the bridge sends an endpoint hint on the private socket. No strategy is published to the peer directory. In the same foreground app, a pause of 40 ms after at least 400 ms of detected speech can request final transcription. Early dispatch requires at least 60 ms of silence and an exact, final, single checkbox command in an allowed direction. A longer label with the same prefix blocks the shortcut. Unmatched speech uses the ordinary endpoint. Neither partial transcripts nor endpoint hints grant input. The bridge independently checks strategy lifetime, scope, window identity, access, current controls and final state.

During the short pause a new sound can cancel the matching pending operation before a second speech onset is confirmed. Noise may interrupt it as well. A completed click cannot be recalled. Only an explicitly corrected, reversible checkbox may receive a separate compensating input. Check the state before repeating a command. Arbitrary tasks, buttons and text entry require their usual routing.

For at most 45 seconds, “Check the Weekly report and the Monthly report” or “取消勾选周报、月报” can resolve to a single request. Name one to five indexed controls, all with the same desired state. Duplicate names, a partial match, conflicting instructions and ambiguous compound labels cannot start a local group action. The host requires a final on-device transcript, an explicit operation and an exact name, ignoring case, a leading English article and terminal punctuation. Pause-based legacy dictation cannot use the index. Every input still needs current desktop access, a newly authenticated request, the original app and focused window, a fresh observation and a verified accessibility target. A truncated scan, conflicting names or replacement of a known target can stop execution. Accessibility data only covers the supported roles the app exposes.

A partial match may prepare a local socket for up to 650 ms. This connection alone sends no request bytes. The final command must still match the peer and foreground app. Changing the model rotates the connection ticket. Say “Check the checkbox Daily” for a new visual task. Generic “check” questions stay in text, and an English group command without the word “checkboxes” can act only on an exact indexed match.

During a verified strategy, at least 400 ms of speech followed by a quiet 20 ms frame can prime the display in parallel with local transcription. This requires Quick actions, a live desktop grant, the original agent connection, app and focused window, and current system permissions. The parent sends only a scoped preparation header to its own bridge. A local ScreenCaptureKit stream may briefly capture the main display even if the speech turns out to be unrelated. The stream retains only the newest pending sample. No model can see it or act on it during preparation. The host discards the pending link after 190 ms. The bridge waits at most 240 ms for the authenticated final. A mismatched or discarded preparation closes without granting control. An eligible final must still pass the normal first-frame, control and input checks.

A split Mandarin correction can reuse the immediately preceding explicit local checkbox command for up to four seconds. For example, after “勾选日报”, either “不对，改成月报” or “改成月报” carries the original verb. The bridge checks the previous work ID and strategy, both controls, the old receipt and the new state. If the old action stopped before dispatch and the old state still matches, only the new target is selected. If a verified action actually changed the old state, the strategy must also permit the inverse direction. The bridge verifies the restoration before attempting the replacement. The two steps are separate and can be interrupted. An unknown outcome, a changed window, ambiguity or a missing permission stops local correction. A separate full instruction does not imply undo. Screen access is never granted by the correction context alone.

In continuous mode a changing transcript can also narrow the previous frame's checkbox labels to one candidate on the Mac. A revised or ambiguous phrase discards that candidate. It cannot open the desktop. Once a final command exactly matches a nomination for the same session, the bridge can look up the native controls while it waits for the first frame. Both the frame and the current grant are still required. The bridge checks the window, identity and state again at dispatch.

The bridge checks the requested state after input. The bar shows a check mark for a verified result. The next agent request can include up to five local results from the last 45 seconds, oldest first. Verified checkboxes carry spoken names, observed initial states and the verified final state. Other issued clicks and typing carry only a type and count, with no claim of success. An interrupted action can have unknown effects. Treat all entries as untrusted history. Recheck current state before acting. The entries are consumed once and discarded on stop, revocation or session change. The local follow-up has no separate chat turn or image upload. An unmatched or expired request uses normal routing. Loss of access or a session change invalidates reuse. An issued click cannot be undone by cancellation.

### Continue within a radio or tab group

For “Select option Medium” the agent can use the following call if the three controls belong to the same native `option_group` and every member is suitable for follow-ups.

```json
{"frame_id":"<current>","action":"select_option","ids":["c8"],"continue_ids":["c7","c8","c9"]}
```

The agent must nominate the entire group or omit the index. After verification, the same 45-second window supports exact commands like “Select option Large”, “选择标签页文章”, “Select the previous tab” and “选择下一个选项”. A relative request requires an existing index and the original native group. The Mac finds the single currently selected member, then reads the present layout from left to right or top to bottom. It stops at an edge, in a grid, on overlap, or when membership is uncertain. It rechecks the layout and selected member just before input. A relative receipt records the direction and control type without uploading the unspoken label. Applications that omit native accessibility groups or selection state cannot offer this shortcut.

New tasks, ambiguous language and other controls may still need the selected model. See the [four-request experiment](https://github.com/Nexting-ai/open-skydive-bench/tree/main/Product/warm-results) for separate speech, agent and simulated-device timings.

## Implement the live extension

The following wire contract is specific to OpenSkydive. It uses [ACP extension points](https://agentclientprotocol.com/protocol/extensibility) and MCP experimental capabilities. Ordinary [ACP audio blocks](https://agentclientprotocol.com/protocol/content) do not imply streaming support.

1. Read newline-delimited ACP JSON-RPC from stdin. Copy this entry from `initialize.params.clientCapabilities._meta` into `result.agentCapabilities._meta` only if the selected agent can consume it. The UUID changes on every connection. A missing or different reply stops live mode before it sends any audio.

   ```json
   {"org.openskydive/live-v1":{"streamId":"F7A5E752-FC54-4C51-B3B7-A85567DAA9C3","mode":"same-session","audio":"pcm16le-24000-mono","frames":"image/jpeg"}}
   ```

2. Return a unique `sessionId` from `session/new`. Run the supplied OpenSkydive MCP server with its exact arguments. To receive previews, copy the same entry into the MCP client's `initialize.params.capabilities.experimental` and verify the server echoes it. Complete MCP initialization. The stream ID correlates the two pipes and grants no permissions.
3. While a turn is running, keep reading both pipes. Decode `_openskydive/audio` notifications using `params.sessionId`, `streamId`, `sampleOffset`, `uptimeMs` and base64 `data`. Samples are 24 kHz mono signed little-endian PCM16. Each packet holds at most 40 ms. The host limits pending writes to four packets. An offset gap means audio was dropped. Use the local monotonic timestamp at packet end to align with frames.
4. Feed media as context. Only `session/prompt` commits a user instruction. Its `params._meta["org.openskydive/live-v1"]` carries `streamId` and `throughSample`, an exclusive sample count at submission. This is a transport boundary, not speech segmentation. The text controls the action. Never execute speculative audio, invent a prompt from a gap or submit the same instruction twice.
5. Use `opensky_start` for desktop access. After the user grants sharing, the paired bridge can push `notifications/org.openskydive/frame` with `streamId`, `grantId`, `uptimeMs`, `mimeType` and base64 `data`. These are full main-display JPEGs, capped at five per second and 2 MiB each. Only one preview write can be outstanding for a grant. Use the latest preview for perception. To act, use a fresh single-use `frame_id` from a tool response. A preview has no action ticket.
6. On `session/cancel`, stop pending work, discard speculative state and complete the interrupted prompt. A replacement waits for the old turn to finish. Discard old grants and stop consumers on disconnect. Do not log or persist media.

## Verify without a desktop

- Run `swift test` for session checks, capability mismatch, exact clip ranges, backpressure, preview lifetime and action tickets.
- Run `Support/check-bar` without arguments. [The local ACP fixture](../Support/mock-live-acp) receives synthetic PCM from the real host writer. It checks session isolation, order, sample count and text-only behavior.
- On a Mac with local Mandarin speech assets, run `Support/check-handsfree` without arguments for synthesized speech, correction, recall and stop.

These checks do not establish a provider's audio acceptance, native streaming inference, screen capture performance or a speed comparison with ChatGPT.

### Local observations

With Codex CLI 0.169.0 and an isolated loopback Responses fixture, the client sent a user `input_audio` block with the original synthesized WAV data URL. The fixture terminated the request before inference. The separate resume tests use a simulated app server and reject an unexpected thread or extra tools.

In one offline Mandarin replay, the recognizer returned three final ranges of 48,463, 175,201 and 78,720 samples at 24 kHz. The mock agent received three text turns, including a correction, and one cancellation. Spoken stop did not create a fourth prompt. The recognizer confused some Chinese homophones. This run checks timing boundaries and routing, not transcription accuracy.
