# eventing-bridges Specification

## Purpose

Provide shared bridge domain types, error classification, safe clock adaptation,
retry backoff and failure policies, structured logging enrichment, and telemetry
observers for integrating `moonrockz/eventing` into Moon-Lander applications
without requiring mediator, actor, or host dependencies.

## ADDED Requirements

### Requirement: Classify event store errors without string matching

The root package SHALL classify every `EventStoreError` case into a typed
`EventStoreErrorKind` enum and determine its failure disposition without
matching error text.

#### Scenario: Concurrency conflict classification

- **WHEN** a caller classifies `EventStoreError::ConcurrencyConflict`
- **THEN** it receives `EventStoreErrorKind::ConcurrencyConflict` and a retryable conflict disposition

#### Scenario: Non-retryable store error classification

- **WHEN** a caller classifies `DuplicateEventId`, `CodecError`, `InvalidStream`, or `StorageError`
- **THEN** it receives the matching `EventStoreErrorKind` case and a non-conflict disposition without inspecting message strings

### Requirement: Structured error formatting and log properties

The root package SHALL format `EventStoreError` values into human-readable
messages and produce structured log properties that carry typed identifiers and
error kinds without leaking raw event payloads or custom secrets.

#### Scenario: Concurrency conflict log properties

- **WHEN** a caller extracts log properties from `EventStoreError::ConcurrencyConflict`
- **THEN** the properties include the error kind and `stream_id` and omit event payload data

#### Scenario: Codec error log properties

- **WHEN** a caller extracts log properties from `EventStoreError::CodecError`
- **THEN** the properties include the error kind and the `event_type` when present, without including raw payload bytes or JSON

### Requirement: Safe epoch-millisecond clock adapter

The root package SHALL provide a pure clock adapter that converts a
caller-supplied epoch-millisecond function into an `@eventing.Clock` without
aborts or panics on negative readings.

#### Scenario: Valid epoch-millisecond reading

- **WHEN** the supplied function returns a non-negative epoch-millisecond timestamp
- **THEN** the adapted `Clock::now()` returns a `Timestamp` with that exact millisecond value

#### Scenario: Negative clock reading

- **WHEN** the supplied function returns a negative millisecond value
- **THEN** the adapted `Clock::now()` clamps to `Timestamp::zero()` instead of aborting or panicking

### Requirement: Immutable backoff policy with smart constructor

The root package SHALL provide a positive `AttemptCount` (`>= 1`, raising
`AttemptCountError` on zero or negative values) and an immutable `BackoffPolicy`
with private fields, a smart constructor rejecting invalid bounds or
multipliers with `BackoffPolicyError`, valid-by-construction helpers, and pure
overflow-safe attempt-delay computation capped at `max_delay`.

#### Scenario: Attempt count boundaries

- **WHEN** a caller parses `0` and `-1` as an `AttemptCount`
- **THEN** both fail with `AttemptCountError::NonPositive`
- **AND** `AttemptCount::first()` and parsing `1` succeed

#### Scenario: Invalid backoff bounds

- **WHEN** a caller constructs a `BackoffPolicy` with `max_delay` less than `initial_delay`
- **THEN** construction raises `BackoffPolicyError::MaxDelayBelowInitial` holding both `TimeLimit` values

#### Scenario: Non-positive backoff multiplier

- **WHEN** a caller constructs a `BackoffPolicy` with a multiplier of `0` or `-1`
- **THEN** construction raises `BackoffPolicyError::NonPositiveMultiplier` holding the rejected value

#### Scenario: Exponential saturation and overflow safety

- **WHEN** a caller computes delays for `AttemptCount` values `1`, `2`, `3`, and `100`
- **THEN** each delay grows by the multiplier up to `max_delay`, saturates at `max_delay`, and never overflows or aborts

#### Scenario: Fixed backoff policy

- **WHEN** a caller constructs `BackoffPolicy::fixed(limit)`
- **THEN** construction cannot fail and every attempt returns `limit`

### Requirement: Typed failure policy and failure limit

The root package SHALL provide a smart-constructed `FailureLimit` (`>= 1`,
raising `FailureLimitError` on zero or negative inputs) and an immutable
`FailurePolicy` enum (`RetryForever` or `StopAfter`) that takes an
`AttemptCount` and decides purely whether to retry with a `TimeLimit` delay or
stop.

#### Scenario: Failure limit boundaries

- **WHEN** a caller parses `0` and `-1` as a `FailureLimit`
- **THEN** both fail with `FailureLimitError::NonPositive`
- **AND** parsing `1` succeeds

#### Scenario: Stop after reaching failure limit

- **WHEN** a `FailurePolicy::StopAfter` with limit `2` evaluates `AttemptCount` values `1`, `2`, and `3`
- **THEN** attempt `1` yields `Retry` with the backoff delay for attempt `1` and attempt `2` or greater yields `Stop`

#### Scenario: Retry forever with backoff

- **WHEN** a `FailurePolicy::RetryForever` evaluates any `AttemptCount`
- **THEN** it always yields `Retry` with the backoff policy delay for that attempt

### Requirement: Structured logging enrichment without payload leakage

The root package SHALL provide helpers that enrich a Moon-Lander `Logger` with
typed `StreamId`, optional `StreamType`, `ProjectionName`, and safe
`EventMetadata` correlation and causation properties without logging raw custom
metadata values by default.

#### Scenario: Enrich logger with stream and projection context

- **WHEN** a caller enriches a `MemoryLogger` with a `StreamId`, `StreamType`, or `ProjectionName`
- **THEN** logged events include `eventing.stream_id`, `eventing.stream_type`, or `eventing.projection` context properties

#### Scenario: Enrich logger with metadata identifiers only

- **WHEN** a caller enriches a `MemoryLogger` with `EventMetadata` containing a `CorrelationId`, a `CausationId`, and a custom entry such as `auth_token`
- **THEN** logged events include `eventing.correlation_id` and `eventing.causation_id` and omit the custom entry

### Requirement: Composable telemetry observer

The root package SHALL provide an immutable `EventingObserver` value that
records typed `EventingTelemetryEvent` values, supports no-op, custom,
logger-backed, and combined observers, and runs purely without I/O or an event
loop.

#### Scenario: Logger-backed observer records lifecycle events

- **WHEN** an `EventingObserver::from_logger` receives command execution, command failure, batch processed, batch failed, and projection stopped events
- **THEN** it writes structured log entries at `Debug` or `Information` for normal outcomes, `Warning` for retryable failures, and `Error` for terminal failures

#### Scenario: Combining observers fans out in order

- **WHEN** a caller combines two observers with `combine` and records an event
- **THEN** both observers receive the event in order and neither original observer is mutated
