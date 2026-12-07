# eventing-actors Specification

## Purpose

Bridge `moonrockz/eventing` deciders, catch-up projections, and reactors to
Moon-Lander typed actors so stream writes serialize per actor mailbox,
projections run under deterministic timer scheduling and failure policies, and
every actor protocol stays testable without real sleeps.

## ADDED Requirements

### Requirement: Single-writer event-sourced Decider actor

The actors bridge package SHALL provide a `DeciderActor` that owns one
`StreamId`, hydrates initial state and `StreamVersion` from an `EventStore`
(with optional `SnapshotConfig` and `Upcaster`) on startup, processes typed
`DeciderMessage` commands sequentially through its mailbox, and answers
`QueryState` from its hydrated in-memory state.

#### Scenario: Sequential command execution and warm state query

- **WHEN** a caller spawns a `DeciderActor` for a stream and sends two `Execute` commands followed by `QueryState`
- **THEN** both commands persist in order against the `EventStore` without re-reading the stream between commands and `QueryState` returns the evolved state

#### Scenario: Startup hydration from existing stream and snapshot

- **WHEN** a `DeciderActor` starts on a stream that already contains events or a snapshot
- **THEN** `QueryState` immediately returns the hydrated state and subsequent commands append with `ExpectedVersion::Exact` at the hydrated version

### Requirement: Optimistic concurrency re-hydration in Decider actor

When an external writer advances the stream and `EventStore::append` raises
`ConcurrencyConflict`, the `DeciderActor` SHALL re-hydrate state from the store
and retry according to its `RetryPolicy`, updating cached state only on commit.

#### Scenario: External write resolved by re-hydration retry

- **WHEN** another writer appends an event to the stream before the actor executes a command and `RetryPolicy` permits retries
- **THEN** the actor re-hydrates the missed event, re-decides the command, commits cleanly, and replies with `Ok(CommandOutcome::Accepted)`

#### Scenario: Retry ceiling exhausted

- **WHEN** `ConcurrencyConflict` persists past `RetryPolicy::max_attempts`
- **THEN** the actor replies with `Err(EventStoreError::ConcurrencyConflict)` and leaves its cached state synchronized with the store

### Requirement: Explicit terminal behavior and optional event fan-out

The `DeciderActor` SHALL honor a typed `TerminalBehavior` (`KeepAlive` or
`StopAfterReply`) when `Decider::is_terminal` becomes true, and SHALL support
optional post-commit event fan-out to an actor `Topic[StoredEvent[E]]` or
`Subject[StoredEvent[E]]` strictly after persistence succeeds.

#### Scenario: Stop after reaching terminal state

- **WHEN** a `DeciderActor` configured with `TerminalBehavior::StopAfterReply` commits a command whose resulting state satisfies `is_terminal`
- **THEN** the actor delivers the reply first and then terminates cleanly

#### Scenario: Post-commit fan-out skips no-ops and rejections

- **WHEN** a `DeciderActor` has an event fan-out target and processes `Accepted`, `NoOp`, and `Rejected` outcomes
- **THEN** only the `StoredEvent[E]` values from `Accepted` are published in stream order after `EventStore::append` succeeds

### Requirement: Pure Receive testability for Decider actors

The actors bridge package SHALL expose a `decider_receive` builder returning an
immutable `@actors_rt.Receive` value so unit tests can drive `DeciderActor`
protocols deterministically via `run_messages` or `run_test` without spawning a
full actor scope.

#### Scenario: Deterministic Receive test with in-memory store

- **WHEN** a test drives `decider_receive` with `run_messages` against an `InMemoryEventStore`
- **THEN** command execution, state queries, and stop messages run deterministically without real clocks or sleeps

### Requirement: Supervised catch-up Projection actor

The actors bridge package SHALL provide a `ProjectionActor` that drives a
`CatchUpRunner[E]` inside an actor using `ActorContext::timers()`, supporting
typed `ProjectionMessage` (`Poll`, `Wake`, `Status`, `Stop`), configurable
`CatchUpMode` (`SingleBatch` or `DrainAll`), `BackoffPolicy`, `FailurePolicy`,
and `CodecFailurePolicy`.

#### Scenario: Poll schedule and immediate Wake

- **WHEN** new events are appended while a `ProjectionActor` waits for its next poll timer and a caller invokes `ProjectionActorRef::wake`
- **THEN** the actor processes the new events immediately without waiting for the poll interval to expire

#### Scenario: Exponential backoff and recovery on transient store errors

- **WHEN** `CatchUpRunner` raises a store error under `TestClock` and then succeeds on a later attempt
- **THEN** the actor transitions to `BackingOff`, schedules retries at `BackoffPolicy` intervals driven by `TestClock::advance`, resets consecutive failures on success, and updates `ProjectionStatus`

#### Scenario: Failure limit or non-retryable codec error stops projection actor

- **WHEN** consecutive store failures reach `FailureLimit` or a `CodecError` occurs under `CodecFailurePolicy::StopImmediately`
- **THEN** the actor records `ProjectionStopped` on its `EventingObserver`, invokes any configured failure callback, and terminates cleanly

#### Scenario: Graceful stop cancels timers and drains current batch

- **WHEN** a caller sends `ProjectionActorRef::stop`
- **THEN** the actor cancels active poll and backoff timers, finishes any in-flight batch, and replies before exiting

### Requirement: Reactor actor handler bridge

The actors bridge package SHALL provide a `reactor_projection_handler` that
adapts a `Reactor[E, C]` into a `ProjectionHandler[E]` dispatching emitted
commands to a target async dispatcher or actor `Subject` with propagated
`CorrelationId` and `CausationId` derived from each `StoredEvent::event_id`.

#### Scenario: Reactor handler dispatches commands per stored event

- **WHEN** a `CatchUpRunner` delivers a batch of `StoredEvent[E]` records to `reactor_projection_handler`
- **THEN** each emitted command is dispatched in event and emission order with preserved `correlation_id` and `causation_id` set to the triggering event ID
