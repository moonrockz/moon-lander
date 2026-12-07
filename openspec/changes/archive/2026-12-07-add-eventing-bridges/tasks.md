# Tasks: Add eventing bridges

Owning Epic: `lander-9u3`

Prerequisite: `moonrockz/eventing@0.1.0` must be published on mooncakes.io before
group 1 begins so `pkgs/eventing/moon.mod` pins the registry version directly
with no local path dependency. Groups 2 and 3 depend on group 1 and can run in
parallel. Group 4 depends on groups 2 and 3. Each group lands its own tests,
generated interfaces (`pkg.generated.mbti`), and documentation.

## 1. Tracer bullet: module scaffold, boundary validator, and root bridge types

Bead: lander-9u3.1

- [x] 1.1 Scaffold `moonrockz/moon-lander-eventing` in `pkgs/eventing/` pinned to `"moonrockz/eventing@0.1.0"` and the workspace version, register `./pkgs/eventing` in `moon.work`, add it to the seventeen-library allowlist in `scripts/publish.mbtx` and `ReleaseLibrary` in `scripts/check-framework-registry.mbtx`, and update `scripts/versions.mbtx` checks (MOD-1). Verify with `mise run validate:versions`, `mise run validate:publication`, and `mise run test:scripts`.
- [x] 1.2 Update `scripts/validate-packages.mbtx` with the thirteenth framework module, `external_limits` (`["moonrockz/eventing"]`), `Runtime dependency direction` permission for `pkgs/eventing`, and `eventing_package_errors` enforcing strict subpackage isolation (MOD-1, MOD-2). Add script tests for every scenario in `specs/framework-modules/spec.md` and verify with `mise run validate` and `mise run test:scripts`.
- [x] 1.3 Implement root error classification (`EventStoreErrorKind`, `FailureDisposition`, `classify_store_error`, `store_error_disposition`, `format_store_error`, `store_error_properties`) and safe epoch-millisecond clock adaptation (`clock_from_epoch_millis`) in `pkgs/eventing/` (BRG-1). Verify unit tests covering every `EventStoreError` and `CodecError` case plus negative, zero, and positive clock readings pass on `wasm`, `wasm-gc`, `js`, and `native`.
- [x] 1.4 Implement positive `AttemptCount` (`AttemptCountError`, `first`, `next`, `parse`), immutable `BackoffPolicy` (`BackoffPolicyError`, `new`, `fixed`, `default`, overflow-safe `delay_for_attempt`), and `FailureLimit` / `FailurePolicy` / `FailureDecision` in `pkgs/eventing/` (BRG-1). Verify smart-constructor boundary tests on each side of every limit and saturation tests pass on all four targets.
- [x] 1.5 Implement secret-safe logging enrichment (`logger_with_stream`, `logger_with_projection`, `logger_with_metadata`, `metadata_properties`) and composable `EventingObserver` / `EventingTelemetryEvent` in `pkgs/eventing/` (BRG-2). Verify with `@logging.MemoryLogger` tests that correlation/causation IDs are logged, custom metadata keys are omitted by default, and combined observers fan out in order on all four targets.
- [x] 1.6 Update module and library counts in `AGENTS.md`, `CODING_STANDARDS.md` Section 7, `CONTRIBUTING.md`, and `README.md`, write `pkgs/eventing/README.mbt.md`, commit `pkgs/eventing/pkg.generated.mbti`, and verify with `mise run format`, `mise run lint`, and `mise run check`.

## 2. Mediator bridge

Bead: lander-9u3.2

- [x] 2.1 Add `pkgs/eventing/mediator` with `StreamCommand[C]`, async `decider_sender`, context metadata extractor support, and `EventingObserver` telemetry hooks (MED-1). Verify unit tests covering `Accepted`, `NoOp`, `Rejected`, `EventStoreError`, and context metadata extraction against `InMemoryEventStore` on `wasm`, `js`, and `native` and `moon check --deny-warn` on `wasm-gc`.
- [x] 2.2 Add post-commit `EventPublisher[Ctx, E]` (`per_event` and `batch`, `DispatchMode::Sequential` and `Concurrent`), `PublishFailurePolicy` (`PropagateError` and `RecordAndContinue`), and `MediatorBridgeError::PostCommitPublishFailed` (MED-2). Verify unit tests confirm publication occurs strictly after commit, skips `NoOp`/`Rejected`/`EventStoreError`, and honors both failure policies.
- [x] 2.3 Add pure synchronous `decider_step_sender` returning `Result[DeciderDecision[S, E], R]`, `publish_events_sync`, optional `reject_on_domain_rejection` middleware (sync and async), and `reactor_topic_handler` with `CorrelationId` and `CausationId` propagation (MED-3). Verify pure sync tests run on all four targets and async reactor tests verify causal lineage and zero-command silence.
- [x] 2.4 Write `pkgs/eventing/mediator/README.mbt.md`, commit `pkgs/eventing/mediator/pkg.generated.mbti`, and verify subpackage isolation and full checks with `mise run format`, `mise run lint`, `mise run validate`, and `mise run check`.

## 3. Actors bridge

Bead: lander-9u3.3

- [x] 3.1 Add `pkgs/eventing/actors` with warm single-writer `DeciderActor`, `DeciderMessage`, `DeciderActorRef`, `TerminalBehavior`, startup hydration (stream + optional `SnapshotConfig` + `Upcaster`), optimistic concurrency re-hydration up to `RetryPolicy`, and optional post-commit event fan-out to an actor `Topic` or `Subject` (ACT-1). Verify unit tests cover sequential commands, warm `QueryState`, external-writer conflict recovery, retry exhaustion, `StopAfterReply`, and fan-out filtering.
- [x] 3.2 Expose pure `decider_receive` returning `@actors_rt.Receive` and verify deterministic tests using `@actors_rt.run_messages` and `@actors_rt.run_test` against `InMemoryEventStore` with zero sleeps (ACT-1, TST-1).
- [x] 3.3 Implement timer-driven supervised `ProjectionActor`, `ProjectionMessage`, `ProjectionActorRef`, `CatchUpMode`, `CodecFailurePolicy`, `ProjectionStatus`, and `reactor_projection_handler` (ACT-2). Verify deterministic `@actors_rt.TestClock` tests cover scheduled polling, immediate `wake()`, exponential backoff progression, recovery resets, `FailureLimit` stops, `CodecFailurePolicy::StopImmediately`, graceful `stop()`, and reactor causal propagation with zero real sleeps.
- [x] 3.4 Write `pkgs/eventing/actors/README.mbt.md`, commit `pkgs/eventing/actors/pkg.generated.mbti`, and verify subpackage isolation and full checks with `mise run format`, `mise run lint`, `mise run validate`, and `mise run check`.

## 4. Hosting bridge, four-target acceptance, registry checks, docs, and archive

Bead: lander-9u3.4

- [x] 4.1 Add `pkgs/eventing/hosting` with `EventingScope`, `with_eventing`, `EventingScope::start_projection` (built on `moonrockz/moon-lander-runtime`), and `runtime_clock()` (HST-1). Verify builds on all four targets (`wasm`, `wasm-gc`, `js`, `native`) and verify scope lifecycle, root-cancellation protection, and worker stop behavior.
- [x] 4.2 Implement `ProjectionServiceOptions`, `StartupMode`, `TerminalFailureMode`, `RunningProjection`, `ProjectionServiceError`, `projection_service`, and `reactor_service` with bounded capacity-1 coalesced wake/stop signaling, immediate idle wake on stop, graceful in-flight batch drain, terminal failure host-stop policy, and structured logging (HST-2). Verify unit tests cover `Background` vs `CatchUpBeforeReady`, `BuildFailed`, `StartupFailed`, coalesced `wake()`, immediate stop during long poll interval, in-flight batch drain, `StopHost` vs `StopServiceOnly`, and `reactor_service` causal metadata.
- [x] 4.3 Add cross-package acceptance suite `tests/eventing-acceptance/` exercising mediator + actors + hosting bridges end-to-end on all four targets, using `moonrockz/moon-lander-runtime/driver::run_virtual` (with `EventingScope::start_projection` plus `projection_service` compilation) on `wasm-gc` and `@hosting.run` on `wasm`, `js`, and `native` with zero sleeps (TST-1).
- [x] 4.4 Add mise file task `.config/mise/tasks/check/eventing` backed by `scripts/check-eventing.mbtx` that enforces non-zero tests on every target leg, wire it into `scripts/check.mbtx` and CI, and add four-target isolated candidate registry consumers for root, `mediator`, `actors`, and `hosting` in `scripts/check-framework-registry.mbtx` (TST-1, `framework-publication`). Verify with `mise run check:eventing`, `mise run check:framework-registry`, and `mise run test:scripts`.
- [x] 4.5 Write `pkgs/eventing/hosting/README.mbt.md` and the module guide in `docs/guides/eventing/`, commit `pkgs/eventing/hosting/pkg.generated.mbti`, and verify with `mise run validate:guides` and `mise run build:site`.
- [x] 4.6 Run the full Strict verification gate (`mise run format`, `mise run lint`, `mise run validate`, `mise run check`, `mise run check:eventing`, `mise exec -- openspec validate --all --strict`) and verify every check passes before archiving.

## Workflow follow-up

- In the pull request that completes group 4 (`lander-9u3.4`), archive the change with `mise exec -- openspec archive add-eventing-bridges --yes` and re-run `mise run openspec:verify`.
- After each story PR merges, close its bead with `bd close <id> --reason "Landed in #<pr> (<sha>)"`, update epic `lander-9u3` to point to the archived change once all four stories close, close the epic, and run `bd dolt pull && bd dolt push`.
- Ask the owner before cutting a GitHub release or publishing to mooncakes.io.
