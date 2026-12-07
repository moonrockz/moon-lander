# Tasks: Account for real host clock jitter in time_limits conformance scenario

## 1. Pass Clock to time_limits and verify on all four targets

Bead: lander-ez6

- [x] 1.1 Update `time_limits` in `tests/runtime-conformance/scenarios.mbt` to take `clock~ : Clock` (`Virtual` requires exact `50L`; `RealHost` requires `>= 50L - clock.rounding()` and `< 1000L`), add boundary unit tests for `Clock::timed_out_in_window`, pass `RealHost` from `core_wbtest.mbt` and `Virtual` from `kernel_wbtest.mbt`, and verify with `mise run check:runtime`.
- [x] 1.2 Verify with `mise run format`, `mise run lint`, `mise exec -- openspec validate --all --strict`, and `mise run openspec:verify`.

## Workflow follow-up

- Follow AGENTS.md for review, archive and tracker closure.
