# Proposal

## Why

Applications that use `moonrockz/moon-lander-actors/workers` can route and supervise single requests, but they must still write custom orchestration for multi-target fan-out, quorum or best-effort completion, progress updates during long calls, and multi-service worker pools. For example, loading a multi-workspace board or running partitioned document checks requires sending independent calls across worker slots, cancelling slow branches once a completion rule is satisfied, and reporting partial progress before the final result arrives.

## What Changes

- Add a `moonrockz/moon-lander-actors/coordination` package for structured scatter-gather fan-out and partitioned map-reduce over any typed async call target (including `ManagedPool`, `WorkerPool`, `Router`, or direct actor references).
- Support checked fan-out bounds (`FanOutLimit`), typed branch identities (`BranchId`), completion policies (`All`, `FirstSuccessful`, `Quorum(QuorumCount)`, and `BestEffort`), one end-to-end `Deadline`, and cooperative cancellation of remaining branches once the policy settles.
- Extend `moonrockz/moon-lander-actors/workers` with Majordomo-inspired worker capabilities:
  - Named worker services (`ServiceName`) so one managed pool or service router can register and dispatch independent service pools without a separate broker process.
  - Optional typed partial progress replies (`Partial` before `Final`) on worker sessions so long-running jobs can emit structured progress without breaking the existing `Session::Session` constructor.
  - Explicit opt-in retry policy (`RetryPolicy`: `NoRetry` by default; `Idempotent(RetryBudget)` only for callers that declare idempotent work and retryable failure classification).
  - Optional session liveness probes (`HeartbeatSpec`, disabled by default for local child processes) for adapters that bridge remote or long-lived worker connections.

## Capabilities

### New Capabilities

- `actor-coordination`: Structured scatter-gather fan-out, completion policies (`All`, `FirstSuccessful`, `Quorum`, `BestEffort`), bounded concurrency, end-to-end deadlines, branch cancellation, and partitioned map-reduce aggregation over typed call targets.

### Modified Capabilities

- `actor-workers`: Add named service dispatch (`ServiceName`), optional progressive partial replies on worker sessions, explicit opt-in retry policies for idempotent work, and optional heartbeat liveness probes while keeping existing fixed/elastic constructors and no-replay defaults unchanged.

## Tracking

Epic `lander-oqy` (`lander-oqy.1`, `lander-oqy.2`, `lander-oqy.3`).

## Impact

- Adds package `pkgs/actors/coordination/` inside `moonrockz/moon-lander-actors` with pure state-machine types and a portable async driver across `wasm`, `wasm-gc`, `js`, and `native`.
- Extends `pkgs/actors/workers/` in a backward-compatible way; existing `WorkerPool`, `ManagedPool`, `Router`, and `Session` callers keep their current constructors, types, and non-replaying default behavior.
- Adds four-target acceptance coverage in `tests/actors-acceptance/` and manual local benchmarks for scatter-gather and partitioned reduction.
- **Out of scope:** ZeroMQ wire transport, network clustering, distributed consensus, state replication, automatic replay of non-idempotent active work, host CPU/memory probing, compiler/linter diagnostics (`lander-hkw`), and UI packages.
