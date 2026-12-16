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
/** A one-based number in a single observation. Never a native device handle. */
export type Check = readonly [direction: "on" | "off", target: number];
const lifetimeMs = 45_000;
type Stamp = { scope: number; expected: string };
export type PreparedChecks = Readonly<Stamp & {
  direction: Check[0]; targets: readonly number[]; expires: number;
}>;

function validGroup(ids: readonly number[], initial: Check) {
  if (ids.length < 2 || ids.length > 16 || !["on", "off"].includes(initial[0])) return false;
  if (!ids.includes(initial[1]) || new Set(ids).size !== ids.length) return false;
  for (const id of ids) if (!Number.isSafeInteger(id) || id <= 0) return false;
  return true;
}

function live(lease: PreparedChecks, now: number) {
  return Number.isFinite(now) && now >= lease.expires - lifetimeMs && now < lease.expires;
}

/** A model can nominate peers for the same operation. No free-form aliases,
 * scripts, coordinates or additional actions are accepted. */
export function nominations(raw: unknown, initial: Check, eligible: (id: number) => boolean): number[] | undefined {
  if (!Array.isArray(raw) || raw[0] !== "prepare" || raw[1] !== initial[0]) return;
  if (raw.length < 4 || raw.length > 18) return;
  const ids = raw.slice(2);
  return validGroup(ids, initial) && ids.every(id => eligible(id)) ? ids : undefined;
}

/** Arm only after a verified action. The expected stamp includes the actual
 * postcondition. Advancing the stamp never extends the lease. */
export function afterCheck(receipt: string, action: Check, stamp: Stamp, targets: readonly number[],
  previous?: PreparedChecks, now = performance.now()): PreparedChecks | undefined {
  if (receipt !== "verified" || !targets.includes(action[1]) || !Number.isFinite(now)) return;
  if (!Number.isSafeInteger(stamp.scope) || !stamp.expected || typeof stamp.expected !== "string") return;
  if (!previous && !validGroup(targets, action)) return;
  if (previous && (previous.scope !== stamp.scope || !live(previous, now) ||
      previous.direction !== action[0] || targets !== previous.targets)) return;
  return Object.freeze({ scope: stamp.scope, expected: stamp.expected, direction: action[0],
    targets: previous?.targets ?? Object.freeze([...targets]),
    expires: previous?.expires ?? now + lifetimeMs });
}

/** The host must supply one unambiguous exact command in the same authorized
 * session, then validate the frame again just before posting input. */
export function preparedCheck(lease: PreparedChecks, action: Check, stamp: Stamp, now = performance.now()): boolean {
  return live(lease, now) && stamp.scope === lease.scope && stamp.expected === lease.expected &&
    lease.direction === action[0] && lease.targets.includes(action[1]);
}
