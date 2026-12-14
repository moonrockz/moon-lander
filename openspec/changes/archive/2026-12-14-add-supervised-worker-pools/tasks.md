# Tasks

## 1. Route and supervise typed calls

Bead: lander-0jk.1

- [x] 1.1 Route a typed request through a lazy session and test its reply.
- [x] 1.2 Share round robin and keyed selection with existing actors. Test admission and slot isolation.
- [x] 1.3 Port the priority queue, supervisor and lifecycle driver. Test failure, cancellation and shutdown.
- [x] 1.4 Document the API, measure the queue and verify the four targets.

## 2. Supervise elastic membership

Bead: lander-0jk.2

- [x] 2.1 Parse typed bounds and durations. Test both sides of each limit and keep fixed pools and actor groups compatible.
- [x] 2.2 Implement rendezvous selection. Test the example scores, ties, key collisions, order independence and minimal movement on all four targets.
- [x] 2.3 Add the pool supervisor actor and a pure scaling policy. Test independent demand, hot keys, cooldown, failed starts and idle removal with a virtual clock.
- [x] 2.4 Fence and transfer queued calls across revisions. Test priority, cancellation, stale events, rollback, shutdown and no replay.
- [x] 2.5 Expose resize and queue measurements. Document the API, compare fixed and elastic dispatch in a manual benchmark and pass the strict gate.

## 3. Dispatch by readiness and bound pending work

Bead: lander-0jk.3

- [x] 3.1 Add typed FirstAvailable selection and ready credits to fixed and elastic pools. Test cold start, variable job duration, priority, growth, stale offers and retirement.
- [x] 3.2 Add checked pending and waiter limits before mailbox submission. Test Reject, Suspend, WaitUntil, cancellation, transfer, failure and shutdown at capacity.
- [x] 3.3 Carry an absolute deadline from submission. Test each phase with a virtual clock, including expiry exactly at dispatch and no replay after uncertain execution.
- [x] 3.4 Add opt-in coalescing for equal waiting reads. Test independent deadlines, cancellation, key isolation and capacity accounting.
- [x] 3.5 Report queue and admission outcomes, document both dispatch paths, benchmark skewed job durations manually and verify fixed compatibility and all four targets.
