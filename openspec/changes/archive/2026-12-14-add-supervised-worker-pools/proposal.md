# Proposal

## Why

Mission Control isolates CPU work in child processes. With one worker, a read for one workspace can wait behind a build for another. Independent jobs can also wait behind a busy worker while another worker is idle. Without an admission limit or a deadline, the backlog can keep growing.

## What Changes

Add typed worker sessions, one supervisor actor per slot and a scoped pool. Share round robin and fixed key selection with groups of existing actors. Preserve direct actor delivery.

Add an elastic pool with a minimum and maximum size. A pool supervisor actor changes membership. Rendezvous hashing limits the keys that move. A handoff keeps one owner per key while capacity changes. Keep the fixed pool as the framework default.

For interchangeable workers, add `FirstAvailable` dispatch. A ready session offers one place and a busy session offers none. Keep keyed work on its owner. Add bounded admission, optional coalescing of equivalent waiting calls and a deadline that starts at submission. Preserve the existing fixed constructor and direct actor sends.

## Capabilities

### New Capabilities

- `actor-workers` covers routing, queue priority, supervised sessions, elastic membership, readiness, backpressure and request deadlines.

### Modified Capabilities

None.

## Tracking

Epic `lander-0jk`.

## Impact

Add a package to `moonrockz/moon-lander-actors` for worker pools and local routers. Add a helper to the actor runtime for a request that selects its own target. Existing actors retain their ownership and mailbox rules. The design records scatter-gather as a subsequent coordination capability. ZeroMQ transport, remote service registration, heartbeats, MapReduce, host resource detection, process I/O, clustering, state replication, new event loops and automatic retry of active work are out of scope.
