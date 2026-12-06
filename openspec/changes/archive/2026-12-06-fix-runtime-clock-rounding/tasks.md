# Tasks: Allow 1 ms of rounding for a sleep on a real host clock

## 1. The rounding of a real host clock

Bead: lander-lfo

- [x] 1.1 Give `clock_sleep` in `tests/runtime-conformance/scenarios.mbt` a `Clock` enum (`Virtual`, `RealHost`) that derives the rounding, pass `RealHost` from the core harness and `Virtual` from the kernel harness. Verify with `mise run check:runtime`.
- [x] 1.2 Verify with `mise run format`, `mise run lint` and `mise exec -- openspec validate --all --strict`.

## Workflow follow-up

- Follow AGENTS.md for review, archive and tracker closure.
