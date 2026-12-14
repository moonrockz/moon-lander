# Actor coordination

`moonrockz/moon-lander-actors/coordination` provides structured scatter-gather fan-out and partitioned map-reduce over any typed async call target (`ManagedPool`, `WorkerPool`, `Router`, or direct actors) on `wasm`, `wasm-gc`, `js`, and `native`.

## Pure state machine

`GatherState` models bounded concurrency, completion policies (`All`, `FirstSuccessful`, `Quorum`, `BestEffort`), deadline expiry, and cooperative branch cancellation as pure state transitions:

```mbt check
///|
test "pure quorum state settles early and cancels remaining branches" {
  let a = @coordination.BranchId::parse("alpha")
  let b = @coordination.BranchId::parse("beta")
  let c = @coordination.BranchId::parse("gamma")
  let limit = @coordination.FanOutLimit::from_int(3)
  let quorum = @coordination.QuorumCount::from_int(2)
  let state : @coordination.GatherState[Int32, String] = @coordination.GatherState::new(
    [a, b, c],
    policy=Quorum(quorum),
    limit~,
  )
  let (s1, _) = state.step(Start)
  let (s2, _) = s1.step(BranchSucceeded(c, 3))
  let (s3, actions) = s2.step(BranchSucceeded(a, 1))
  assert_eq(actions, [CancelActive([b]), Complete(Satisfied)])
  assert_eq(s3.report().succeeded(), [(a, 1), (c, 3)])
}
```

## Async scatter-gather and map-reduce

Use `scatter_gather` to fan out independent calls with a concurrency limit and optional `@workers.Deadline`, and `map_reduce` to fold succeeded partition values in deterministic original partition order.

Keep workspace-affine caches intact: scatter across independent workspaces first, and only partition within a workspace over immutable snapshots after measuring a net gain.
