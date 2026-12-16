# OpenSkydive architecture

[Overview](../README.md) · [简体中文](ARCHITECTURE.zh-CN.md) · [User guide](GUIDE.md)

For an existing agent, [embed the TypeScript module](../Runtime/README.md) in the current session. The agent supplies transcripts and screen observations, plans with its own model, checks each action and records the outcome.

## Live mode in the Mac app

A local command or a model can propose a click. Only [`LiveLoop`](../Sources/AssistantCore/LiveLoop.swift) can accept your approval and ask macOS to perform it. Screen capture runs on your Mac even while a model request is in flight.

```mermaid
flowchart TD
    A["Voice or keyboard"] --> C["LiveLoop · current turn"]
    B["ScreenCaptureKit"] --> C
    C -->|Local commands| D["OCR or text input"]
    C -->|Vision model| E["Review a frozen frame"]
    E -->|You approve sharing| F["Validate the full reply"]
    D -->|Click or type| G["Preview the action"]
    F -->|Click or type| G
    G -->|You approve one action| H["Recheck frame and focus"]
    H -->|MacDesktop sends input| J["Observe screen changes"]
    classDef control fill:#1649a8,color:#fff,stroke:#1649a8
    classDef review fill:#fff4d6,color:#583a03,stroke:#c8912e
    classDef step fill:#edf5ff,color:#153580,stroke:#7496ce
    class C control
    class E,G review
    class A,B,D,F,H,J step
```

## How it works

1. **Capture the screen.** [LiveSession](../Sources/OpenSkydive/LiveSession.swift) encodes each frame as a JPEG and a 192 × 108 grayscale copy. The app compares the small images locally to detect changes near a click or across the screen. The OCR queue keeps only the newest pending frame.
2. **Choose a target.** For `点击 Activate`, [Apple Vision OCR](../Sources/AssistantCore/LocalGuidance.swift) must find one matching label. The app uses the center of its box and flips the vertical coordinate because Vision measures from the bottom. `指向 Activate` just draws a marker. `输入 Sky42` supplies text directly.
3. **Or ask a model.** In vision mode, sending one reviewed JPEG, task and action history requires a button press. [StreamingPlanner](../Sources/AssistantCore/StreamingPlanner.swift) shows fragments as a draft. Only a complete stream with `finish_reason: "stop"` followed by `[DONE]` reaches the [action parser](../Sources/AssistantCore/Planning.swift). A `done` reply displays a message and ends the turn.
4. **Approve once.** Real input must be enabled. The frame must be less than 30 seconds old and pass the screen comparison. The loop switches to `executing` before starting input, so a second approval cannot repeat it. [MacDesktop](../Sources/OpenSkydive/MacDesktop.swift) uses Accessibility to check the target app and the element at the click location or the focused text field before posting input events.
5. **Look for feedback.** A changed JPEG prompts you to check the result. A notification can also change the picture. If no change is detected within 900 ms of waiting, the loop returns to `ready` without retrying. In vision mode the next frame needs fresh consent.

<details>
<summary>How does the app detect a stale click?</summary>

[Scene.differs](../Sources/AssistantCore/LiveLoop.swift) counts grayscale samples whose brightness has changed by more than 18 on a 0–255 scale. Five such samples in a 13 × 9 area around the target, or more than 4% across the image, invalidate the click. A small change elsewhere can pass. This comparison can miss a subtle change, so check the marker before approving.

</details>

## What if you change your mind?

Say “换成指向设置” (point to Settings instead) while the old request is pending. [VoiceTurns](../Sources/AssistantCore/VoiceTurns.swift) signals a correction as the transcript changes. The loop replaces the turn ID **before** cancelling the worker. Both the streaming draft and final reply must match that ID. A late reply from the previous turn is discarded.

The default **350 ms** pause helps decide when a new phrase is stable. A final transcript can arrive sooner, and a stop command skips the wait. During typing, the app rechecks the turn and focus for each character. Text already sent stays in the field. [Inspect the interruption tests](../Tests/AssistantCoreTests/LiveLoopTests.swift).

## Source map

[Package.swift](../Package.swift) defines the Mac app, its core logic and a test target. Start at [Entry.swift](../Sources/OpenSkydive/Entry.swift) to see how the app wires the UI to the control loops and the desktop.

| Directory | What to read |
| --- | --- |
| [Sources/OpenSkydive](../Sources/OpenSkydive) | [WorkspaceView](../Sources/OpenSkydive/WorkspaceView.swift) routes the four tabs. [Dictation](../Sources/OpenSkydive/Dictation.swift) handles on-device speech. [GuideSession](../Sources/OpenSkydive/GuideSession.swift) provides the screen stream and text highlights. |
| [Sources/AssistantCore](../Sources/AssistantCore) | `LiveLoop` runs Live mode. [Playground](../Sources/AssistantCore/Playground.swift) simulates a desktop. [TaskLoop](../Sources/AssistantCore/TaskLoop.swift) runs the separate, single-frame Task assistant. |
| [Tests/AssistantCoreTests](../Tests/AssistantCoreTests) | Simulated devices and delayed responses exercise interruption, approval and stale frames. |
| [Support](../Support) | Build scripts, a [loopback server](../Support/check-live) and a [disposable test window](../Support/Target.swift). |

**Inside the Mac app** · [ChatPlanner](../Sources/AssistantCore/ChatPlanner.swift) calls a vision endpoint through `StreamingPlanner`. `MacDesktop` implements `LiveDevice`. These are Swift interfaces inside the app. External clients can use the [Mac app’s agent connections](../README.md#mac-app-connections).

**What happens to a late reply?** In [ten simulated interruptions](https://nexting-ai.github.io/open-skydive/interruption-tests/), the old request returned a valid typing action every time. The test device executed it zero times. [Read the Swift test](https://github.com/Nexting-ai/open-skydive/blob/23425d0ded58352bca46afa9ca738cb64fc1a92b/Tests/AssistantCoreTests/LiveLoopTests.swift#L91-L108) or [download the observations](https://nexting-ai.github.io/open-skydive/data/results.csv).

## Development

```bash
Support/swift-local test
Support/check-live
```

The first command runs the Swift tests. The second requires Python 3. A temporary loopback server sends a suggestion in two chunks. The test checks that a native text view stays empty until approval, then receives “你好 Mac”. The view lives inside the test process. No keystrokes go to other apps.

## Roadmap and contributions

Test a correction while a click is in flight. The original request must stop issuing actions, and the same session must still record the result of any input already sent. Verify an unknown outcome before retrying.

When testing an integration, include the client version, connection method and what the agent received after you took over. Model compatibility reports and measurements of how quickly typing stops are also welcome.

[Report a result or issue](https://github.com/Nexting-ai/open-skydive/issues) with your macOS and Swift versions, the tab you used, steps to reproduce, and what happened. Remove tokens, personal information and sensitive screenshots before posting.
