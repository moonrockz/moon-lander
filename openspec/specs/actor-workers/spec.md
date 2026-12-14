# actor-workers Specification

## Purpose

Route independent jobs across typed destinations and isolate the failure of each worker session.

## Requirements

### Requirement: Fixed routes
A local router SHALL select one existing actor by explicit member order and a fixed pool SHALL select one owned slot. Both SHALL support round robin per attempt and stable hash modulo a fixed size of 1 through 64. The router SHALL preserve the selected actor's admission, failure and reply rules without a second mailbox.

#### Scenario: Independent calls
- **WHEN** three round robin attempts target two actors
- **THEN** the targets are the first, second and first actors in order

#### Scenario: Backpressure
- **WHEN** a keyed nonblocking send selects a full actor
- **THEN** the caller sees full and no other member gets the message

### Requirement: Priority and cancellation
Each slot SHALL run one call at a time. In each shared or slot queue, waiting interactive calls SHALL precede batch calls in FIFO order per tier. Queue cancellation SHALL leave active work in place.

#### Scenario: A short read arrives during a long build
- **WHEN** a build runs, two batch jobs wait and an interactive read arrives before the first waiting job is cancelled
- **THEN** the build finishes, the read runs next and only the second batch job follows

### Requirement: Independent session lifetimes
Each slot SHALL have a local actor that owns its supervisor state. The pool SHALL start and initialize a session on demand, bound its handshake and active call waits, retire idle sessions and stop each session within its grace period or request a kill and wait for exit. On failure it SHALL fail the active call without replay, apply the slot restart budget and respect backoff. Shutdown SHALL reject new calls and release pending callers.

#### Scenario: One session fails
- **WHEN** a call in the first of two warm slots fails at the transport boundary
- **THEN** only that slot loses its session and the second slot serves its next call without another initialization

#### Scenario: An exit arrives before the final reply
- **WHEN** a session exits during a call and the adapter then returns a valid buffered reply
- **THEN** the active caller receives that reply and a later call cannot use the exited session

#### Scenario: A worker times out
- **WHEN** a worker exceeds its call deadline
- **THEN** the caller gets a timeout, the session is killed and other slots can continue

#### Scenario: Restart window
- **WHEN** a slot exhausts its budget and the oldest failure subsequently leaves the window
- **THEN** the slot refuses calls until a restart fits the budget and then starts on demand

#### Scenario: Closed pool
- **WHEN** a caller submits after shutdown
- **THEN** the caller gets a stopping error without waiting for a worker

### Requirement: Portable workers
The worker pool SHALL run with the framework runtime on all four supported targets and accept a caller supplied session factory.

#### Scenario: In-memory worker
- **WHEN** a consumer supplies an in-memory doubling worker and sends 21
- **THEN** the caller receives 42 without process I/O

### Requirement: Elastic pool supervision
WHEN a consumer selects elastic sizing, one pool supervisor actor SHALL own membership within checked bounds of 1 through 64 slots. The pool SHALL start at its minimum, allow one resize at a time and preserve per-slot supervision. The fixed pool SHALL remain the default.

#### Scenario: Invalid limits
- **WHEN** the minimum is zero, the maximum exceeds 64, the minimum exceeds the maximum or a policy duration is nonpositive
- **THEN** construction fails with a typed error before any actor or session starts

#### Scenario: Sustained independent demand
- **WHEN** two keys contend at the wait threshold, an addition can separate them, the cooldown has elapsed and capacity is available
- **THEN** the supervisor reserves one slot and publishes it only after initialization succeeds

#### Scenario: No useful growth
- **WHEN** only one key is busy in a keyed pool, pressure clears before the threshold, the cooldown is active or the pool is at its maximum
- **THEN** the supervisor starts no additional slot

#### Scenario: Failed growth
- **WHEN** the candidate fails initialization and a stale readiness event arrives
- **THEN** the previous membership continues serving, the failed candidate is cleaned up and its restart budget and backoff still apply

#### Scenario: Idle capacity
- **WHEN** a slot has no pending or active work for the idle interval after the cooldown
- **THEN** the supervisor may remove it only above the minimum and must wait for exit before reusing capacity

### Requirement: Rendezvous placement
A keyed elastic pool SHALL select the greatest unsigned 64-bit score of the key and stable slot ID, using the lowest ID on a tie. Slot order and session restarts SHALL leave placement unchanged.

#### Scenario: Addition and removal
- **WHEN** a member joins and then leaves a stable set
- **THEN** only keys won by that member change owner and all return to their original owner after removal

#### Scenario: Portable selection
- **WHEN** the same key hashes and slot IDs are supplied in different orders on all four targets
- **THEN** every target selects the same slot, including for a tie and a score with the high bit set

### Requirement: Safe membership changes
During a resize a keyed pool SHALL keep one dispatch owner per key, preserve priority, FIFO order within a tier and cancellation of waiting calls, and never replay an active call.

#### Scenario: Work in flight
- **WHEN** a key moves while one call runs, two wait and one of the waiting calls is cancelled
- **THEN** the active call settles on its original slot before the new slot dispatches the remaining call exactly once

#### Scenario: Stale submission
- **WHEN** a caller sends with an old membership revision during a handoff
- **THEN** the pool permits a new lookup only if the previous slot did not admit the call

#### Scenario: Stop during resize
- **WHEN** shutdown overlaps startup, transfer or retirement
- **THEN** admission closes, all waiting callers receive a stopping result, all sessions are reaped and no late event can reopen the pool

### Requirement: Dispatch to available sessions
WHEN a fixed or elastic pool uses FirstAvailable, the pool SHALL hold independent calls in one shared priority queue and reserve the oldest valid ready credit before dispatch. Each eligible idle session SHALL offer one credit after initialization or completion of a reusable call. A keyed call SHALL retain its owner regardless of other credits.

#### Scenario: Cold start and variable job duration
- **WHEN** two independent jobs reach a cold two-slot pool and a third arrives while both workers are busy
- **THEN** both sessions start on demand and the first one to finish takes the third job

#### Scenario: No credit during cancellation or retirement
- **WHEN** the active caller cancels while the worker keeps running or an idle worker begins draining
- **THEN** neither worker can receive a new call in that state

#### Scenario: Shared queue priority
- **WHEN** two batch calls wait, an interactive call joins and a reusable session finishes
- **THEN** the interactive call takes the next credit and the batch calls retain their order

#### Scenario: Duplicate and late offers
- **WHEN** a consumed offer arrives twice or an offer arrives from a previous session
- **THEN** the pool ignores it and dispatches no extra call

#### Scenario: Lost reservation
- **WHEN** the slot refuses a reservation before invocation
- **THEN** the call retains its original place and deadline, and only a definite refusal allows another assignment

#### Scenario: Independent growth
- **WHEN** independent work waits through the growth threshold with all slots busy, cooldown complete and capacity below the maximum
- **THEN** the supervisor reserves one additional slot without requiring distinct keys

### Requirement: Bounded admission
New elastic and FirstAvailable pools SHALL enforce a positive pending limit before mailbox submission. A bounded pool SHALL count each waiting caller once through reservation and transfer. It SHALL support Reject, Suspend and WaitUntil, bound the number of blocked producers and release capacity exactly once on dispatch or removal.

#### Scenario: Work limit reached
- **WHEN** the pending limit is full and a producer selects Reject
- **THEN** the producer receives a typed overload result without adding work or blocking control messages

#### Scenario: Bounded producers
- **WHEN** a suspended producer waits at the waiter limit and another producer tries to wait
- **THEN** the extra producer receives overload and the first can proceed when capacity opens

#### Scenario: Shutdown at capacity
- **WHEN** the pool closes with producers blocked and a reservation in transfer
- **THEN** every waiting caller receives a stopping result once and all permits are recovered

### Requirement: Request deadline
WHEN a caller supplies a deadline, the pool SHALL apply it from submission through execution, including admission, startup, backoff and handoff. The pool SHALL distinguish pre-dispatch expiry from execution timeout and SHALL never start expired work.

#### Scenario: Admission expires first
- **WHEN** the WaitUntil limit arrives before the request deadline while capacity remains full
- **THEN** the producer receives an admission timeout and its work never enters the queue

#### Scenario: Deadline during transfer
- **WHEN** a queued job reaches its deadline during a change of owner
- **THEN** neither owner invokes the job and the expiry consumes no worker restart budget

#### Scenario: Deadline during execution
- **WHEN** a job starts with less time remaining than its execution timeout and exceeds the remaining time
- **THEN** the pool reports an active timeout, retires the session and never replays the job

### Requirement: Optional coalescing of waiting reads
WHEN a consumer explicitly declares equivalent waiting reads, the pool SHALL share one invocation only for equal consumer keys and priorities. Each caller SHALL retain its own admission permit, deadline and cancellation. By default calls SHALL remain separate.

#### Scenario: Independent recipients
- **WHEN** two equivalent reads wait and one expires before dispatch
- **THEN** only the remaining caller receives the result of one invocation

#### Scenario: All callers leave
- **WHEN** the last recipient of a shared queued read cancels
- **THEN** the pool releases all remaining permits for that read and no worker invokes it

#### Scenario: Different context
- **WHEN** two reads have different freshness or authorization keys, different priorities or one has already started
- **THEN** they do not share an invocation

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
