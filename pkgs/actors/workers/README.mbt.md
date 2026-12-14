# Route a message or supervise a worker

Import `moonrockz/moon-lander-actors/workers` as `@workers`.

Use a `Router` when the actors already exist. Give it an ordered, read-only
array of references. It does not own or monitor members between requests.
The router selects one reference before the first wait. Its `try_send`,
`send` and `ask` use that mailbox directly. A full or closed member keeps
its turn. A rejected send has no fallback.

Use a `WorkerPool` when each slot must acquire and release a resource. One
local actor per slot owns the supervisor state. Session startup, calls, exit
observation and timers run in child tasks. A failed call returns an error
to its caller. Other slots continue. There is no replay.

## Choose a route

The default is round robin. Each attempt takes a turn, even if the caller
later cancels. For a warm cache, supply `Keyed` with a pure hash function.
Use the same hash and size at every producer that must agree on a slot.

```mbt check
///|
test "the same key selects the same slot" {
  let size = @workers.PoolSize(4)
  assert_eq(size.slot(17UL).to_int(), 1)
  assert_eq(size.slot(21UL).to_int(), 1)
}
```

The mapping is hash modulo size. A resize can move keys. A hot key
still uses one slot. One pool has 1 to 64 slots and defaults to one.

## Supply a session

Call `WorkerPool::start` inside a task group. Pass
`launch=task => group.spawn_bg(task, no_wait=true)`. Each launched task
must run once, stay in the group, and finish cleanup before the group exits.
The driver gets a slot and returns a fresh `Session` or a failure reason.
It owns partial acquisitions until it returns. Acquisition must respond to
cancellation. The pool limits initialization and each active call separately.

- `initialize` checks that the session can accept work.
- `invoke` gets a call ID and request. Check the reply ID in the adapter.
  Return a transport failure as `Err`. Return an application rejection
  inside `Ok` so the session can stay warm.
- `close` requests a normal exit. `kill` forces an exit after the grace
  period or on call failure. Both must be safe if the worker just exited.
- `wait_exit` lets multiple tasks observe the same exit status. Cancelling
  a waiter must leave the worker and the other waiters alone.

Waiting interactive calls go ahead of waiting batch calls. Each tier is
FIFO. A call in progress finishes first. The queue is unbounded. Limit
outstanding requests at the producer when traffic can exceed capacity.
Queue wait does not count against the active call timeout. Cancelling a
queued call removes it when the supervisor receives the cancellation.
Cancelling an active caller does not retract the call.

Shutdown seals all slots before it waits for cleanup. A failed session
uses the restart budget of its slot. A temporary session fails waiting
work immediately. Permanent and transient sessions both use backoff on
failure and start on demand. Clean idle retirement never starts a new
session until there is work.

A session can use a child process to run CPU work on another core. Local
actors alone share the cooperative scheduler. The library does no process
I/O. See the [portable in-memory example](../../../tests/actors-acceptance/workers.mbt).

## Bound work and change capacity

Use `ManagedPool::start` with the same launcher and driver when the
producer needs backpressure, deadlines or changing membership. Choose one
dispatch policy for the lifetime of a pool.

- `Keyed(hash, same_key)` keeps related calls together. Supply a stable
  unsigned hash and compare the original keys for equality. A hash collision
  can put unrelated work on the same worker. Equality still keeps separate
  reads distinct. Fixed sizes use modulo. Elastic sizes use rendezvous
  hashing over stable slot IDs.
- `FirstAvailable` gives the next interactive or batch job to the longest
  available healthy session. Use this for interchangeable workers. A busy
  session stays occupied even after its caller cancels.

```mbt check
///|
test "an elastic policy and bounded queue" {
  let policy = @workers.ElasticPolicy(
    minimum=@workers.PoolSize(1),
    maximum=@workers.PoolSize(4),
    threshold=@lander_core.TimeLimit::millis(100),
    cooldown=@lander_core.TimeLimit::seconds(5),
    idle=@lander_core.TimeLimit::seconds(60),
  )
  let sizing : @workers.PoolSizing = Elastic(policy)
  let limits = @workers.QueueLimits(pending=64, waiters=8)
  assert_eq(sizing.maximum().to_int(), 4)
  assert_eq(limits.pending(), 64)
}
```

Pass `sizing=Fixed(size)` for a fixed bound or `sizing=Elastic(policy)`
to start at the minimum. One control actor reserves at most one change
at a time. A keyed pool grows when waiting work can separate from a
competing key. One hot key stays serial. A new session joins after it
initializes. During handoff queued work keeps its priority and place.
The new owner waits for the old owner's active call to settle. The host
chooses a ceiling based on its process and memory budget. Placement
provides local affinity only. It cannot grant exclusive rights to a
persistent stream across pools or hosts.

Each caller occupies one pending permit until dispatch or removal.
At capacity, the default `Reject` returns `Overloaded`. Use `Suspend`
or `WaitUntil(limit)` for a bounded FIFO of blocked producers. Once
that list fills, both policies return `Overloaded`. Pass a single
`deadline=Deadline::after(budget)` through preparation and the call.
Expiry reports `Admission`, `Queued` or `Execution`. The session
timeout still caps execution. Never assume an expired invocation had
no effects.

Only set `coalesce` when two waiting calls are interchangeable,
including permissions, freshness and payload. Matching calls must have
the same priority and, for keyed work, the same key. A shared read uses
one invocation and retains individual permits, deadlines and results.

Use `metrics()` for a snapshot. The synchronous `measure` callback
receives admission outcomes, resize and handoff events, dispatch and
elapsed execution time. Keep it short. The optional `observe` callback
reports slot queue wait and unexpected exits. The [managed pool
examples](../../../tests/actors-acceptance/managed.mbt) and [elastic
examples](../../../tests/actors-acceptance/scaling.mbt) use in-memory
sessions. Run `mise run bench:actors -- native` for manual comparisons.

## Named services, partial replies, retries and heartbeats

- **`ServiceDirectory`:** Register independent `ManagedPool` instances under
  parsed `ServiceName` keys so saturation in one service never consumes another
  service's admission permits.
- **`ProgressivePool` / `ProgressiveSession`:** Emit ordered typed partial
  updates during an active call while keeping `Session::Session` unchanged for
  single-reply workers. Late updates after completion, timeout or cancellation
  are dropped automatically.
- **`RetryPolicy`:** Defaults to `NoRetry` so active work is never replayed
  automatically. Callers with idempotent work can opt in with
  `Idempotent(RetryBudget, classifier)`, bounded by both the retry budget and
  the original absolute `Deadline`.
- **`HeartbeatSpec`:** Disabled by default in `WorkerSpec::default()` for local
  child processes. Remote or long-lived sessions can opt in with a positive
  probe interval, a positive `max_missed` count, and a `probe` callback on
  `Session::Session`.

```mbt check
///|
test "parse service name, retry budget and heartbeat spec" {
  let service = @workers.ServiceName::parse("analysis")
  let retry = @workers.RetryBudget(max_retries=2, backoff=[
    @lander_core.TimeLimit::millis(10),
  ])
  let heartbeat = @workers.HeartbeatSpec(
    interval=@lander_core.TimeLimit::millis(50),
    max_missed=2,
  )
  assert_eq(service.to_string(), "analysis")
  assert_eq(retry.max_retries(), 2)
  assert_eq(heartbeat.max_missed(), 2)
}
```
