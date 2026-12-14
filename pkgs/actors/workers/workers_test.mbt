///|
test "worker limits reject invalid inputs and keep identifiers positive" {
  for n in [-1, 0, 65] {
    assert_true(
      (Ok(@workers.PoolSize(n)) catch { error => Err(error) })
      is Err(InvalidPoolSize(_)),
    )
  }
  assert_eq(@workers.PoolSize(1).slot(99UL).to_int(), 0)
  assert_eq(@workers.PoolSize(64).slot(127UL).to_int(), 63)
  assert_true(
    (Ok(@workers.CallId(0L)) catch { error => Err(error) })
    is Err(InvalidCallId(0L)),
  )
  assert_eq(@workers.CallId(1L), @workers.CallId::first())
  assert_eq(
    @workers.CallId(9223372036854775807L).next(),
    @workers.CallId::first(),
  )
  assert_true(
    (Ok(@workers.RestartCount(0)) catch { error => Err(error) })
    is Err(InvalidRestartCount(0)),
  )
  let limit = @lander_core.TimeLimit::millis(10)
  let count = @workers.RestartCount(1)
  assert_true(
    (Ok(@workers.RestartBudget(max_restarts=count, window=limit, backoff=[])) catch {
      error => Err(error)
    })
    is Err(EmptyBackoffSchedule),
  )
  let budget = @workers.RestartBudget(max_restarts=count, window=limit, backoff=[
    limit,
  ])
  assert_eq(budget.backoff_for(@workers.RestartCount(3)), limit)
}

///|
test "both FIFO tiers preserve old snapshots across reversal and cancellation" {
  let empty = @workers.PriorityCallQueue::empty()
  let one = @workers.CallId::first()
  let two = one.next()
  let three = two.next()
  let four = three.next()
  let original = empty
    .enqueue(one, Batch)
    .enqueue(two, Batch)
    .enqueue(three, Batch)
  let (first, q) = original.dequeue()
  assert_eq(first, Some({ call_id: one, priority: Batch, }))
  let q = q.enqueue(four, Interactive).enqueue(one, Batch)
  let (found, q) = q.remove(two)
  assert_true(found)
  assert_false(q.remove(two).0)
  assert_eq(q.length(), 3)
  assert_eq(q.drain_all().0, [
    { call_id: four, priority: Interactive, },
    { call_id: three, priority: Batch, },
    { call_id: one, priority: Batch, },
  ])
  assert_eq(original.dequeue().0, first)
  assert_true(empty.is_empty())
}

///|
test "one failed startup exhausts a one-failure window until its exact boundary" {
  let limit = @lander_core.TimeLimit::millis(10)
  let budget = @workers.RestartBudget(
    max_restarts=@workers.RestartCount(1),
    window=limit,
    backoff=[limit],
  )
  let sup = @workers.WorkerSupervisor(
    spec=@workers.WorkerSpec(restart_budget=budget),
  )
  let call_id = @workers.CallId::first()
  let (starting, actions) = sup.step(
    CallArrived(call_id~, priority=Batch, now=@workers.WorkerTime(0L)),
  )
  assert_eq(actions, [SpawnWorker])
  let (failed, _) = starting.step(
    SpawnOrHandshakeFailed(reason="offline", now=@workers.WorkerTime(1L)),
  )
  assert_eq(failed.state(), Escalated)
  for time in [0L, 10L] {
    assert_eq(
      failed.step(
        CallArrived(call_id~, priority=Batch, now=@workers.WorkerTime(time)),
      ).1,
      [FailRestartBudgetExhausted(call_id~)],
    )
  }
  assert_eq(
    failed.step(
      CallArrived(call_id~, priority=Batch, now=@workers.WorkerTime(11L)),
    ).1,
    [SpawnWorker],
  )
}

///|
test "a buffered final reply keeps the next call for a new session" {
  let now = @workers.WorkerTime(0L)
  let first = @workers.CallId::first()
  let second = first.next()
  let sup = @workers.WorkerSupervisor()
  let (starting, _) = sup.step(CallArrived(call_id=first, priority=Batch, now~))
  let (active, _) = starting.step(HandshakeOk(now~))
  let (queued, _) = active.step(
    CallArrived(call_id=second, priority=Interactive, now~),
  )
  assert_eq(queued.step(FinalReply(call_id=second, now~)).0, queued)
  let (failed, actions) = queued.step(FinalReply(call_id=first, now~))
  assert_true(
    actions[:] is [RecordUnexpectedExit(..), ScheduleBackoffRetry(..)],
  )
  guard failed.state() is Backoff(until~) else { fail("expected backoff") }
  let (restarting, actions) = failed.step(BackoffElapsed(now=until))
  assert_eq(actions, [SpawnWorker])
  assert_eq(restarting.step(HandshakeOk(now=until)).1, [
    DispatchCall(call_id=second),
  ])
}

///|
test "cancellation removes a waiting batch call but cannot interrupt the active call" {
  let now = @workers.WorkerTime(0L)
  let first = @workers.CallId::first()
  let second = first.next()
  let third = second.next()
  let read = third.next()
  let sup = @workers.WorkerSupervisor()
  let (starting, _) = sup.step(CallArrived(call_id=first, priority=Batch, now~))
  let (active, _) = starting.step(HandshakeOk(now~))
  let (one, _) = active.step(CallArrived(call_id=second, priority=Batch, now~))
  let (two, _) = one.step(CallArrived(call_id=third, priority=Batch, now~))
  let (waiting, _) = two.step(
    CallArrived(call_id=read, priority=Interactive, now~),
  )
  assert_eq(waiting.step(CancelQueued(call_id=first)).0, waiting)
  let (remaining, _) = waiting.step(CancelQueued(call_id=second))
  let (reading, actions) = remaining.step(CallFinished(call_id=first, now~))
  assert_eq(actions, [DispatchCall(call_id=read)])
  let (building, actions) = reading.step(CallFinished(call_id=read, now~))
  assert_eq(actions, [DispatchCall(call_id=third)])
  assert_true(building.queue().is_empty())
}

///|
test "an unexpected idle exit applies backoff and exhausts the restart budget" {
  let budget = @workers.RestartBudget(
    max_restarts=@workers.RestartCount(2),
    window=@lander_core.TimeLimit::millis(100),
    backoff=[@lander_core.TimeLimit::millis(20)],
  )
  let spec = @workers.WorkerSpec(restart_budget=budget)
  let first = @workers.CallId::first()
  let second = first.next()
  let third = second.next()
  let sup = @workers.WorkerSupervisor(spec~)
  let (starting, _) = sup.step(
    CallArrived(call_id=first, priority=Batch, now=@workers.WorkerTime(0L)),
  )
  let (active, _) = starting.step(HandshakeOk(now=@workers.WorkerTime(0L)))
  let (ready, _) = active.step(
    CallFinished(call_id=first, now=@workers.WorkerTime(1L)),
  )
  let (backing_off, actions) = ready.step(
    WorkerExitedUnexpectedly(reason="idle crash", now=@workers.WorkerTime(5L)),
  )
  assert_eq(actions, [RecordUnexpectedExit(reason="idle crash")])
  guard backing_off.state() is Backoff(until~) else {
    fail("expected backoff after first unexpected idle exit")
  }
  assert_eq(until, @workers.WorkerTime(25L))
  let (restarting, actions) = backing_off.step(
    CallArrived(call_id=second, priority=Batch, now=until),
  )
  assert_eq(actions, [SpawnWorker])
  let (active2, _) = restarting.step(HandshakeOk(now=until))
  let (ready2, _) = active2.step(CallFinished(call_id=second, now=until))
  let (escalated, actions) = ready2.step(
    WorkerExitedUnexpectedly(
      reason="idle crash again",
      now=@workers.WorkerTime(30L),
    ),
  )
  assert_eq(actions, [RecordUnexpectedExit(reason="idle crash again")])
  assert_eq(escalated.state(), Escalated)
  assert_eq(
    escalated.step(
      CallArrived(call_id=third, priority=Batch, now=@workers.WorkerTime(50L)),
    ).1,
    [FailRestartBudgetExhausted(call_id=third)],
  )
  assert_eq(
    escalated.step(
      CallArrived(call_id=third, priority=Batch, now=@workers.WorkerTime(106L)),
    ).1,
    [SpawnWorker],
  )
}
