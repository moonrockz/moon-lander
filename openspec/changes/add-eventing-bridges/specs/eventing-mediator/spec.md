# eventing-mediator Specification

## Purpose

Bridge `moonrockz/eventing` deciders, command runners, and reactors to
Moon-Lander synchronous and asynchronous mediator `Sender`, `Topic`, and
`Middleware` pipelines with explicit post-commit publication semantics and
causal metadata propagation.

## ADDED Requirements

### Requirement: Typed stream command envelope

The mediator bridge package SHALL provide an immutable `StreamCommand[C]`
envelope with private fields that pairs a validated `StreamId`, a domain
command `C`, and `EventMetadata`.

#### Scenario: Construct and enrich a stream command

- **WHEN** a caller creates a `StreamCommand` with a `StreamId` and command and calls `with_metadata`
- **THEN** the new value holds the updated `EventMetadata` and the earlier value stays unchanged

### Requirement: Async DeciderRunner command sender

The mediator bridge package SHALL provide a bridge that wraps a
`DeciderRunner[C, S, E, R]` as an async mediator `Sender` executing commands
against the target stream, supporting optional context-derived metadata and
telemetry observation, and preserving `EventStoreError` on storage failure.

#### Scenario: Accepted command returns stored events and records telemetry

- **WHEN** a caller sends a `StreamCommand` through a `decider_sender` and the decider emits events
- **THEN** the events persist to the `EventStore`, the sender returns `CommandOutcome::Accepted`, and the observer receives `CommandExecuted` with outcome `Accepted`

#### Scenario: No-op and rejected commands do not publish events

- **WHEN** a caller sends a command that produces `CommandOutcome::NoOp` or `CommandOutcome::Rejected`
- **THEN** the sender returns that outcome, does not invoke any configured `EventPublisher`, and records the matching `CommandExecuted` telemetry event

#### Scenario: Store failure propagates and records telemetry

- **WHEN** `DeciderRunner::execute` raises an `EventStoreError`
- **THEN** the sender raises that `EventStoreError` without invoking any configured `EventPublisher` and records `CommandFailed` with the classified error kind

#### Scenario: Context metadata enrichment

- **WHEN** a caller supplies a metadata extractor `(Ctx, StreamCommand[C]) -> EventMetadata`
- **THEN** the extracted metadata is passed to `DeciderRunner::execute` and stored on every persisted event

### Requirement: Post-commit domain event publication

The mediator bridge package SHALL support optional publication of committed
`StoredEvent[E]` records to an async mediator `Topic` strictly after
`DeciderRunner::execute` commits, with explicit per-event or batch mode,
sequential or concurrent dispatch, and an explicit `PublishFailurePolicy`.

#### Scenario: Per-event sequential publication preserves stream order

- **WHEN** a command commits multiple events and `EventPublisher::per_event` uses `DispatchMode::Sequential`
- **THEN** the topic receives each committed `StoredEvent[E]` in stream version order only after persistence succeeds

#### Scenario: Per-event concurrent dispatch and batch publication

- **WHEN** a command commits events with `DispatchMode::Concurrent` or `EventPublisher::batch`
- **THEN** the bridge dispatches via `Topic::publish_concurrent` or delivers the full `ReadOnlyArray[StoredEvent[E]]` batch after persistence succeeds

#### Scenario: Post-commit publish failure under PropagateError

- **WHEN** persistence succeeds and the topic raises an error under `PublishFailurePolicy::PropagateError`
- **THEN** the sender raises `MediatorBridgeError::PostCommitPublishFailed` carrying `stream_id`, `failure` (a validated `PublishFailurePosition` holding `committed_count` and `failed_event_index`), `last_version`, and the underlying cause

#### Scenario: Post-commit publish failure under RecordAndContinue

- **WHEN** persistence succeeds and the topic raises an error under `PublishFailurePolicy::RecordAndContinue`
- **THEN** the bridge records the failure on the observer or logger and still returns `CommandOutcome::Accepted` with the committed state and events

### Requirement: Pure synchronous Decider sender

The mediator bridge package SHALL provide a synchronous mediator `Sender` bridge
over a pure `Decider[C, S, E, R]` that evaluates `(S, C)` into
`Result[DeciderDecision[S, E], R]` without I/O or async scheduling, and a
synchronous `Topic` helper for publishing `ReadOnlyArray[StoredEvent[E]]` in
order.

#### Scenario: Pure decider step through sync mediator middleware

- **WHEN** a caller attaches synchronous mediator middleware to `decider_step_sender` and sends `(state, command)`
- **THEN** middleware executes around the pure `Decider`, returning `Ok(DeciderDecision)` with `state_before`, `state_after`, `events`, and `is_terminal`, or `Err(rejection)`

### Requirement: Domain rejection middleware

The mediator bridge package SHALL provide optional mediator middleware for both
sync and async senders that maps a `CommandOutcome::Rejected` value into
`MediatorError::Rejected` via a caller-supplied formatter without altering
`Accepted` or `NoOp` outcomes.

#### Scenario: Rejection mapped to MediatorError

- **WHEN** `reject_on_domain_rejection` wraps a `decider_sender` and a command returns `CommandOutcome::Rejected`
- **THEN** the middleware raises `MediatorError::Rejected` with the formatted reason while `Accepted` and `NoOp` pass through unchanged

### Requirement: Reactor topic handler with causal metadata propagation

The mediator bridge package SHALL provide a bridge that adapts a
`Reactor[E, C]` into an async mediator `Topic` handler, routing each emitted
command `C` to a target `StreamId`, propagating `CorrelationId`, setting
`CausationId` from the triggering `StoredEvent::event_id`, and dispatching each
`StreamCommand[C]` to a target async `Sender` in emitted order.

#### Scenario: Reactor dispatches commands with causal lineage

- **WHEN** a `StoredEvent[E]` with `event_id` and `correlation_id` is published to a topic wired with `reactor_topic_handler`
- **THEN** each command emitted by `Reactor::react` is sent in order to the target `Sender` with the same `correlation_id` and a `causation_id` equal to the triggering `event_id`

#### Scenario: Reactor emits zero commands

- **WHEN** `Reactor::react` returns an empty array for a `StoredEvent[E]`
- **THEN** the target `Sender` is not invoked
