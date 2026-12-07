# Proposal: Account for real host clock jitter in time_limits conformance scenario

## Why

The Windows CI job on PR #185 failed in `tests/runtime-conformance/core_wbtest.mbt`
("time limits follow the clock of the engine") on `js`. The test measured 100 ms of
elapsed host time for a 50 ms timeout on a 1,000 ms sleep and recorded
`"step ended at 100"` instead of `"step ended at 50"`.

The conformance scenario `time_limits` buckets elapsed time with
`(@runtime.now() - start) / 50 * 50`. On a real host clock, OS scheduling jitter on
Windows can delay a 50 ms `setTimeout` callback to 100 ms or more, and Node.js whole-ms
clock rounding can fire it 1 ms early at 49 ms (which buckets to `0`). Both cases break
the bucketing check even when the time limit cancels the 1,000 ms sleep as required.
The neighboring `clock_sleep` scenario already accepts `Clock` (`Virtual` or `RealHost`)
from `lander-lfo` (PR #183), while `time_limits` does not.

## What Changes

- Clarify scenario "The step is too slow" under "Time limits follow the clock of the
  engine" in `async-runtime`: cancellation occurs at 50 ms on a virtual clock, and at or
  after 49 ms and before 1,000 ms on a real host clock.
- Pass `clock~ : Clock` (`Virtual` or `RealHost`) to `time_limits` in
  `tests/runtime-conformance/scenarios.mbt`, keeping exact 50 ms on `Virtual` and
  checking `[50 - clock.rounding(), 1000)` on `RealHost`.
- Add unit tests for `Clock::timed_out_in_window` on every boundary.

No public library API changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `async-runtime`: real host clock bounds for the slow-step time-limit scenario.

## Tracking

- `lander-ez6`: Windows `js` failure on PR #185 and this fix.

## Impact

- `openspec/specs/async-runtime/spec.md`.
- `tests/runtime-conformance/scenarios.mbt`, `core_wbtest.mbt`, `kernel_wbtest.mbt`,
  and `pkg.generated.mbti`.
