# actor-workers Delta Specification

## ADDED Requirements

### Requirement: Named service pools
The workers package SHALL provide a typed `ServiceName` smart constructor and a `ServiceDirectory` that registers and dispatches independent typed pools by service name. Submitting to an unknown or deregistered service name SHALL fail immediately with a typed error without blocking or starting a session.

#### Scenario: Independent service isolation
- **WHEN** `analysis` and `indexing` services are registered and `analysis` is saturated
- **THEN** calls targeting `indexing` continue dispatching immediately without sharing admission limits or queues with `analysis`

#### Scenario: Unknown service rejected
- **WHEN** a caller submits a request for an unregistered service name or an invalid service name string
- **THEN** parsing or lookup fails with a typed error before any pool mailbox receives work

### Requirement: Progressive partial replies
A worker session SHALL optionally support emitting zero or more typed partial updates during an active call before returning the final reply. Existing single-reply `Session` constructors SHALL remain unchanged. Late partial updates arriving after the final reply, timeout, or cancellation SHALL be ignored without leaking callbacks.

#### Scenario: Ordered partial progress before completion
- **WHEN** a long-running call emits two partial updates and then returns a final reply
- **THEN** the caller's progress sink receives the two updates in emission order before the final reply settles

#### Scenario: Late partial update after timeout
- **WHEN** a call times out and the retiring session emits one more buffered partial update
- **THEN** the late update is dropped and the caller sees only the timeout error

### Requirement: Opt-in idempotent retry policy
By default, worker pools SHALL keep `NoRetry` and SHALL never replay active work. WHEN a caller explicitly supplies an `Idempotent(RetryBudget)` policy with a failure classifier, the pool SHALL retry only retryable failures within the checked attempt budget and the remaining absolute request deadline, and SHALL stop retrying on shutdown or cancellation.

#### Scenario: Default policy never replays
- **WHEN** an active call fails under the default policy
- **THEN** the pool fails the caller immediately without re-invoking the request

#### Scenario: Opt-in retry respects deadline and budget
- **WHEN** an idempotent call with a two-retry budget hits one transient failure and succeeds on the second attempt before the deadline
- **THEN** the caller receives the second attempt's result and no third attempt starts

#### Scenario: Non-retryable failure stops immediately
- **WHEN** an idempotent call fails with an error classified as non-retryable
- **THEN** the pool returns that failure immediately without spending the remaining retry budget

### Requirement: Optional session heartbeat probe
Worker pools SHALL keep heartbeat probes disabled by default for local child processes. WHEN a consumer supplies a checked `HeartbeatSpec` (positive interval and positive missed-probe limit) with a session probe hook, the slot supervisor SHALL mark an idle or remote session unhealthy after the missed-probe limit, apply its restart budget, and retire the session cleanly.

#### Scenario: Default local sessions send no probes
- **WHEN** a pool uses the default `WorkerSpec`
- **THEN** no heartbeat timer is armed and CPU-bound calls are bounded only by the call timeout and request deadline

#### Scenario: Missed remote heartbeats trigger supervised recovery
- **WHEN** a session configured with a heartbeat interval and missed-probe limit of two misses two consecutive probes
- **THEN** the slot supervisor kills the unresponsive session, records one failure against its restart budget, and starts a replacement on subsequent demand
