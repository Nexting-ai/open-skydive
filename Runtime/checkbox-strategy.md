# Reuse a checkbox selection

An agent can use [checkbox-strategy.ts](checkbox-strategy.ts) to handle a series of exact checkbox commands with one model request. The host owns speech recognition, permissions, observations and all device input.

Suppose an observation lists **Mail** as 1 and **Calendar** as 2. For “check Mail” the model may return

```json
[["on", 1], ["prepare", "on", 1, 2]]
```

Only Mail may change now. Calendar requires its own final command. The optional second tuple nominates 2–16 distinct, positive, one-based IDs, including the first target. Its direction must match the action (`"on"` or `"off"`).

1. Validate the whole response and match the first action to one exact, unambiguous final command. Pass the second tuple to `nominations(raw, initial, eligible)`. Make `eligible` check that each ID identifies an enabled checkbox with a unique name and readable state. Reject an invalid proposal before dispatch. A plain action creates no prepared selection.
2. Recheck the current grant and observation, apply the first action once, then verify its result. Call `afterCheck(receipt, initial, stamp, targets)` with the validated IDs. Only `"verified"` can start a 45-second lease. Use a numeric `stamp.scope` tied to this grant and view. Build `stamp.expected` from the ordered control identities, roles, enabled flags and verified post-action states. Include a fingerprint of the actual post-action view so a different document with identical controls cannot inherit the suggestion. If you cannot verify the view, discard the suggestion.
3. For “check Calendar”, resolve the final command against a fresh observation. Call `preparedCheck(lease, ["on", 2], currentStamp)` before input. A match still requires a current grant and a fresh device handle. Drafts never authorize input.
4. Replace the lease with `afterCheck(receipt, action, newStamp, lease.targets, lease)`. Pass the exact target array from the current lease. The expected state advances while the original deadline stays fixed.

Discard the lease on pause, grant loss, changed scope, conflicting instructions, failed validation or uncertain results. Never retry an uncertain action automatically.

Run the [tests](checkbox-strategy.test.ts) from the repository root with Node 22.18 or later.

```sh
node --test --experimental-strip-types Runtime/checkbox-strategy.test.ts
```
