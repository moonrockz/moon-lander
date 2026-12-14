# Tasks

## 1. Scatter-gather coordination and map-reduce

Bead: lander-oqy.1

- [x] 1.1 Create `pkgs/actors/coordination/` with checked domain types (`BranchId`, `FanOutLimit`, `QuorumCount`, `CompletionPolicy`, `BranchOutcome`, `GatherReport`) and test both sides of every parse limit across all four targets (`wasm`, `wasm-gc`, `js`, `native`).
- [x] 1.2 Implement the pure `GatherState` state machine (`All`, `FirstSuccessful`, `Quorum`, `BestEffort`, deadline expiry, early cancellation) and verify every transition and edge case with pure unit tests.
- [x] 1.3 Implement the structured async `scatter_gather` driver and `map_reduce` helper over typed async closures and verify concurrency bounds, early cancellation, deterministic reduction order, and task-group cleanup on all four targets in `tests/actors-acceptance/`.
- [x] 1.4 Document `pkgs/actors/coordination/README.mbt.md`, add a manual local benchmark comparing sequential vs scatter-gather fan-out, and verify generated `.mbti` interfaces with `mise run check`.

## 2. Named service pools and progressive partial replies

Bead: lander-oqy.2

- [x] 2.1 Add `ServiceName` smart constructor and `ServiceDirectory` in `pkgs/actors/workers/` and verify service isolation, invalid-name rejection, and unknown-service errors with unit and four-target acceptance tests.
- [x] 2.2 Add optional progressive partial reply support (`Partial` updates gated by `CallId` and session generation) while keeping existing `Session::Session` unchanged, and verify ordered delivery and late-update drop after timeout or cancellation on all four targets.
- [x] 2.3 Update `pkgs/actors/workers/README.mbt.md` and generated `.mbti` interfaces, and pass `mise run check`.

## 3. Opt-in idempotent retry and optional session heartbeats

Bead: lander-oqy.3

- [x] 3.1 Add `RetryPolicy` (`NoRetry` default and opt-in `Idempotent(RetryBudget, classifier)`) on `ManagedPool::call` and verify no-replay default, bounded retries within the absolute request deadline, non-retryable fast-fail, and stop on shutdown/cancellation using a virtual clock across all four targets.
- [x] 3.2 Add checked `HeartbeatSpec` (disabled by default in `WorkerSpec::default()`) and optional session probe handling in `WorkerSupervisor`, and verify default zero-probe behavior and missed-probe kill + restart-budget accounting with pure supervisor tests and four-target acceptance tests.
- [x] 3.3 Update worker documentation and `.mbti` interfaces, run the full strict gate (`mise run check`) and four-target acceptance tests.

## Workflow follow-up

- Create the beads epic and story IDs after maintainer approval and add each `Bead:` line above.
- Archive `add-actor-coordination` in the final PR, close beads with PR and merge SHA, and sync Dolt.
