///|
fn reg_stream(id : String) -> @eventing.StreamId {
  @eventing.StreamId(id) catch {
    _ => abort("valid stream id")
  }
}

///|
fn reg_waiter(id : Int64) -> WaiterId {
  { id, }
}

///|
fn reg_gen(id : Int64) -> Generation {
  { id, }
}

///|
test "EntityRegistry activates once for shared stream and preserves order" {
  let reg = EntityRegistry::new(EntityManagerOptions::default())
  let stream_a = reg_stream("stream-a")
  let w1 = reg_waiter(1L)
  let w2 = reg_waiter(2L)

  let a1 = reg.enqueue(stream_a, w1)
  assert_eq(a1.length(), 1)
  assert_true(
    a1[0] is StartActivation(stream_id~, generation~) &&
    stream_id == stream_a &&
    generation == reg_gen(1L),
  )

  // Second waiter shares the existing activation without starting another.
  let a2 = reg.enqueue(stream_a, w2)
  assert_eq(a2.length(), 0)

  // Activation succeeds: dispatches w1 first.
  let a3 = reg.activation_succeeded(stream_a, reg_gen(1L))
  assert_eq(a3.length(), 1)
  assert_true(
    a3[0] is Dispatch(stream_id~, generation~, waiter_id~) &&
    stream_id == stream_a &&
    generation == reg_gen(1L) &&
    waiter_id == w1,
  )

  // Completing w1 dispatches w2 next.
  let a4 = reg.operation_completed(stream_a, reg_gen(1L), w1)
  assert_eq(a4.length(), 1)
  assert_true(
    a4[0] is Dispatch(stream_id~, generation~, waiter_id~) &&
    stream_id == stream_a &&
    generation == reg_gen(1L) &&
    waiter_id == w2,
  )

  // Completing w2 under default KeepAlive leaves no idle timer.
  let a5 = reg.operation_completed(stream_a, reg_gen(1L), w2)
  assert_eq(a5.length(), 0)
}

///|
test "EntityRegistry enforces MaxPendingPerStream and MaxConcurrentStarts" {
  let opts = EntityManagerOptions::default()
    .with_max_pending_per_stream(MaxPendingPerStream::parse(1))
    .with_max_concurrent_starts(MaxConcurrentStarts::parse(1))
  let reg = EntityRegistry::new(opts)
  let stream_a = reg_stream("stream-a")
  let stream_b = reg_stream("stream-b")

  assert_eq(reg.enqueue(stream_a, reg_waiter(1L)).length(), 1)

  // Stream A pending queue is at its limit of 1.
  let full_pending = reg.enqueue(stream_a, reg_waiter(2L))
  assert_eq(full_pending.length(), 1)
  assert_true(
    full_pending[0]
    is RejectWaiter(
      waiter_id~,
      error=CapacityReached(kind=PendingQueueFull(_), ..),
    ) &&
    waiter_id == reg_waiter(2L),
  )

  // Cold stream B hits concurrent start limit while A is activating.
  let full_starts = reg.enqueue(stream_b, reg_waiter(3L))
  assert_eq(full_starts.length(), 1)
  assert_true(
    full_starts[0]
    is RejectWaiter(
      waiter_id~,
      error=CapacityReached(kind=ConcurrentStartsFull(_), ..),
    ) &&
    waiter_id == reg_waiter(3L),
  )
  assert_true(reg.entries.get(stream_b) is None)
}

///|
test "EntityRegistry removes cancelled waiter before admission and preserves in-flight" {
  let reg = EntityRegistry::new(EntityManagerOptions::default())
  let stream_a = reg_stream("stream-a")
  let w1 = reg_waiter(1L)
  let w2 = reg_waiter(2L)

  ignore(reg.enqueue(stream_a, w1))
  ignore(reg.enqueue(stream_a, w2))
  // Cancel w1 before activation finishes.
  ignore(reg.cancel_waiter(stream_a, w1))

  // Activation dispatches w2 directly; w1 was removed.
  let actions = reg.activation_succeeded(stream_a, reg_gen(1L))
  assert_eq(actions.length(), 1)
  assert_true(actions[0] is Dispatch(waiter_id~, ..) && waiter_id == w2)

  // Cancelling w2 after admission leaves it in-flight until operation_completed.
  ignore(reg.cancel_waiter(stream_a, w2))
  assert_true(
    reg.entries.get(stream_a) is Some(Active(in_flight=Some(active), ..)) &&
    active == w2,
  )
}

///|
test "EntityRegistry fences stale idle timers and chains reactivation after retirement" {
  let delay = @lander_core.TimeLimit::millis(50)
  let opts = EntityManagerOptions::default().with_idle_policy(
    IdlePolicy::RetireAfter(delay),
  )
  let reg = EntityRegistry::new(opts)
  let stream_a = reg_stream("stream-a")

  ignore(reg.enqueue(stream_a, reg_waiter(1L)))
  ignore(reg.activation_succeeded(stream_a, reg_gen(1L)))
  let armed = reg.operation_completed(stream_a, reg_gen(1L), reg_waiter(1L))
  assert_eq(armed.length(), 1)
  assert_true(
    armed[0] is ArmIdleTimer(generation~, ..) && generation == reg_gen(1L),
  )

  // Idle timer fires -> Retiring.
  let retire = reg.idle_timer_fired(stream_a, reg_gen(1L))
  assert_eq(retire.length(), 1)
  assert_true(
    retire[0] is RetireActor(generation~, ..) && generation == reg_gen(1L),
  )

  // Caller arrives during retirement -> queued without overlapping activation.
  let queued = reg.enqueue(stream_a, reg_waiter(2L))
  assert_eq(queued.length(), 0)

  // Retirement completes -> starts fresh generation 2.
  let reactivate = reg.retirement_completed(stream_a, reg_gen(1L), None)
  assert_eq(reactivate.length(), 1)
  assert_true(
    reactivate[0] is StartActivation(generation~, ..) &&
    generation == reg_gen(2L),
  )

  ignore(reg.activation_succeeded(stream_a, reg_gen(2L)))
  ignore(reg.operation_completed(stream_a, reg_gen(2L), reg_waiter(2L)))

  // Stale timer from generation 1 is ignored on generation 2.
  let stale = reg.idle_timer_fired(stream_a, reg_gen(1L))
  assert_eq(stale.length(), 0)
  assert_true(
    reg.entries.get(stream_a) is Some(Active(generation~, ..)) &&
    generation == reg_gen(2L),
  )
}

///|
test "EntityRegistry stop closes ingress, releases startup waiters, and cleans late startups" {
  let reg = EntityRegistry::new(EntityManagerOptions::default())
  let stream_a = reg_stream("stream-a")
  let stream_b = reg_stream("stream-b")

  // Stream A is still activating; stream B is active with an in-flight call.
  ignore(reg.enqueue(stream_a, reg_waiter(1L)))
  ignore(reg.enqueue(stream_b, reg_waiter(2L)))
  ignore(reg.activation_succeeded(stream_b, reg_gen(2L)))

  let stop_actions = reg.begin_stop()
  // Startup waiter on A is rejected immediately; active B keeps draining.
  assert_eq(stop_actions.length(), 1)
  assert_true(
    stop_actions[0] is RejectWaiter(waiter_id~, error=Stopped(_)) &&
    waiter_id == reg_waiter(1L),
  )

  // New ingress is rejected immediately.
  let rejected = reg.enqueue(reg_stream("stream-c"), reg_waiter(3L))
  assert_eq(rejected.length(), 1)
  assert_true(rejected[0] is RejectWaiter(error=Stopped(_), ..))

  // Active B finishes its admitted call -> retires B.
  let drain_b = reg.operation_completed(stream_b, reg_gen(2L), reg_waiter(2L))
  assert_eq(drain_b.length(), 1)
  assert_true(
    drain_b[0] is RetireActor(stream_id~, ..) && stream_id == stream_b,
  )

  // B retires, but A's delayed startup is still in flight -> shutdown waits.
  let done_b = reg.retirement_completed(stream_b, reg_gen(2L), None)
  assert_eq(done_b.length(), 0)

  // Delayed startup for A completes after stop began -> obsolete cleanup!
  let late_a = reg.activation_succeeded(stream_a, reg_gen(1L))
  assert_eq(late_a.length(), 1)
  assert_true(
    late_a[0] is CleanupObsoleteActor(stream_id~, generation~) &&
    stream_id == stream_a &&
    generation == reg_gen(1L),
  )

  // Obsolete cleanup completes -> shutdown finishes!
  let finish = reg.retirement_completed(stream_a, reg_gen(1L), None)
  assert_eq(finish.length(), 1)
  assert_true(finish[0] is NotifyShutdownComplete)
  assert_true(reg.lifecycle == ManagerLifecycle::Stopped)
}
