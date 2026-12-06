# Proposal: Allow 1 ms of rounding for a sleep on a real host clock

## Why

The Release run of 0.19.0 failed in `check:runtime`. On js, the conformance test
"the clock moves with a sleep" measured less than 20 ms after a sleep of 20 ms.

The contract re-exports `moonbitlang/core/async` on js. Its `sleep` uses `setTimeout`,
and its `now` reads the clock of the host in whole milliseconds. Node.js can run a
timer up to 1 ms early on that clock. The spec of `async-runtime` requires a sleep to
end at or after its time, so core on js does not always meet it. The test is correct
to the spec, but the spec asks for more than the engine gives.

## What Changes

- The requirement "Time limits follow the clock of the engine" allows a sleep on a
  real host clock to end at most 1 ms before its time. On a virtual clock, a sleep
  still ends at or after its time.
- The conformance scenario `clock_sleep` takes the clock as an enum, `Virtual` or
  `RealHost`, and derives the rounding from it. The core harness gives `RealHost`
  (1 ms). The kernel harness gives `Virtual` (none), so the virtual clock stays exact.

No public API changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `async-runtime`: the rounding of a sleep on a real host clock.

## Tracking

- `lander-lfo`: the failed Release run and this fix.

## Impact

- `openspec/specs/async-runtime/spec.md`.
- `tests/runtime-conformance/scenarios.mbt`, `core_wbtest.mbt` and its
  `pkg.generated.mbti`.
