# eventing-hosting Specification

## Purpose

Integrate `moonrockz/eventing` catch-up projections, reactors, and clocks into
Moon-Lander's `HostBuilder` lifecycle over `moonrockz/moon-lander-runtime`,
providing structured task ownership, immediate wake signaling, graceful batch
drain on shutdown, terminal failure handling, and structured logging across all
four targets.

## ADDED Requirements

### Requirement: Eventing scope over the four-target runtime contract

The hosting bridge package SHALL provide `EventingScope`, `with_eventing`, and
direct worker launch (`EventingScope::start_projection`) built on
`moonrockz/moon-lander-runtime` so background catch-up workers outlive host
start hooks, survive external root cancellation until graceful drain, compile on
all four targets, and execute on `wasm-gc` under the runtime driver.

#### Scenario: Scope outlives start hook and releases workers on exit

- **WHEN** a host runs inside `with_eventing` with a registered projection service on `wasm`, `js`, or `native`
- **THEN** the background catch-up worker runs after the start hook returns and stops cleanly before `with_eventing` exits

#### Scenario: Four-target execution including wasm-gc

- **WHEN** a test builds `projection_service` on all four targets and runs `with_eventing` with `EventingScope::start_projection` under `moonrockz/moon-lander-runtime/driver` on `wasm-gc` and `@hosting.run` on `wasm`, `js`, and `native`
- **THEN** all four targets build and run the projection worker lifecycle, wake signaling, and graceful stop with zero target-specific workarounds in caller code

### Requirement: Runtime clock adapter

The hosting bridge package SHALL provide `runtime_clock()` backed by
`moonrockz/moon-lander-runtime::now()` through the safe root clock adapter so
event stores and snapshot configurations share the active runtime clock across
all four targets.

#### Scenario: Virtual clock on wasm-gc and wall clock on event-loop targets

- **WHEN** a caller creates an `EventStore` or `SnapshotConfig` with `runtime_clock()`
- **THEN** timestamps match `@runtime.now()` (clamped to `Timestamp::zero()` if negative) on every target without panicking

### Requirement: Hosted catch-up projection service

The hosting bridge package SHALL provide `projection_service` on `HostBuilder[S]`
that constructs a `CatchUpRunner[E]` from `Context[S]` during the start hook,
runs the catch-up loop according to immutable `ProjectionServiceOptions`,
delivers a `RunningProjection` handle via `started`, and reports structured
telemetry and logs with the service and projection names.

#### Scenario: Background startup and coalesced wake signals

- **WHEN** a `projection_service` starts with `StartupMode::Background` and a caller invokes `RunningProjection::wake()` multiple times during or between batches
- **THEN** the start hook returns immediately, repeated wake calls coalesce without blocking the caller, and the worker runs a catch-up pass immediately instead of waiting for `poll_interval`

#### Scenario: Startup catch-up before host ready

- **WHEN** a `projection_service` is configured with `StartupMode::CatchUpBeforeReady`
- **THEN** the start hook completes an initial `catch_up_all` pass before invoking `started`
- **AND** raises `ProjectionServiceError::StartupFailed` if the initial catch-up fails

#### Scenario: Runner factory failure aborts service start

- **WHEN** the caller-supplied runner factory raises an error during the start hook
- **THEN** the start hook raises `ProjectionServiceError::BuildFailed` holding the `ServiceName` and underlying cause

### Requirement: Graceful drain on host shutdown

When the host enters its stop hook, the `projection_service` SHALL wake any
idle or backing-off worker immediately, allow an in-flight batch to finish and
save its checkpoint, exit the worker loop before starting another batch, and
respect the host shutdown timeout.

#### Scenario: Idle worker exits immediately on stop

- **WHEN** a projection worker is waiting between polls with a long `poll_interval` and the host requests shutdown
- **THEN** the worker wakes immediately without waiting for `poll_interval` and completes the stop hook cleanly

#### Scenario: In-flight batch drains and saves checkpoint

- **WHEN** the host requests shutdown while a batch handler is running
- **THEN** the worker finishes the active batch, persists its checkpoint, does not start a new batch, and exits cleanly within the shutdown timeout

### Requirement: Terminal failure policy in hosted workers

When a hosted projection worker exceeds its `FailurePolicy` or hits a
non-retryable failure under its options, it SHALL record `ProjectionStopped`
telemetry, log the error with service and projection context, and apply
`TerminalFailureMode` (`StopHost` stops the host with `ExitCode::failure()`;
`StopServiceOnly` ends only that worker).

#### Scenario: Terminal failure stops host under StopHost

- **WHEN** a projection service configured with `TerminalFailureMode::StopHost` exhausts its `FailurePolicy`
- **THEN** it logs an error, emits `ProjectionStopped`, and calls `context.lifetime.stop_application(exit_code=ExitCode::failure())`

#### Scenario: Terminal failure isolates worker under StopServiceOnly

- **WHEN** a projection service configured with `TerminalFailureMode::StopServiceOnly` exhausts its `FailurePolicy`
- **THEN** the worker stops and records its stopped status without stopping the host application

### Requirement: Hosted reactor service convenience wrapper

The hosting bridge package SHALL provide `reactor_service` on `HostBuilder[S]`
that wires a `Reactor[E, C]`, `EventStore`, `CheckpointStore`, `EventCodec[E]`,
and async command dispatcher into `projection_service`, propagating
`CorrelationId` and setting `CausationId` from each triggering event ID.

#### Scenario: Hosted reactor processes events and stops cleanly

- **WHEN** a host runs `reactor_service` against an event store containing triggering events and then stops
- **THEN** the reactor dispatches commands with propagated correlation and causation metadata, persists checkpoints, and drains cleanly on host stop
