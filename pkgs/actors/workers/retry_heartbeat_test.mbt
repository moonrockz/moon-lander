///|
test "RetryBudget validates max_retries, non-empty backoff, and delay clamping" {
  let d1 = @lander_core.TimeLimit::millis(10)
  let d2 = @lander_core.TimeLimit::millis(50)
  let budget = @workers.RetryBudget(max_retries=2, backoff=[d1, d2])
  assert_eq(budget.max_retries(), 2)
  assert_eq(budget.backoff(), [d1, d2])
  assert_eq(budget.delay_for(-1), d1)
  assert_eq(budget.delay_for(0), d1)
  assert_eq(budget.delay_for(1), d2)
  assert_eq(budget.delay_for(5), d2)

  assert_eq(
    Ok(@workers.RetryBudget(max_retries=0, backoff=[d1])) catch {
      err => Err(err)
    },
    Err(@workers.NonPositiveMaxRetries(0)),
  )
  assert_eq(
    Ok(@workers.RetryBudget(max_retries=-2, backoff=[d1])) catch {
      err => Err(err)
    },
    Err(@workers.NonPositiveMaxRetries(-2)),
  )
  assert_eq(
    Ok(@workers.RetryBudget(max_retries=1, backoff=[])) catch {
      err => Err(err)
    },
    Err(@workers.EmptyRetryBackoff),
  )
}

///|
test "HeartbeatSpec validates max_missed and WorkerSpec keeps heartbeats off by default" {
  assert_eq(@workers.WorkerSpec::default().heartbeat(), None)
  let interval = @lander_core.TimeLimit::millis(25)
  let hb = @workers.HeartbeatSpec(interval~, max_missed=2)
  assert_eq(hb.interval(), interval)
  assert_eq(hb.max_missed(), 2)
  assert_eq(
    Ok(@workers.HeartbeatSpec(interval~, max_missed=0)) catch {
      err => Err(err)
    },
    Err(@workers.NonPositiveMaxMissed(0)),
  )
  assert_eq(
    Ok(@workers.HeartbeatSpec(interval~, max_missed=-1)) catch {
      err => Err(err)
    },
    Err(@workers.NonPositiveMaxMissed(-1)),
  )
}

///|
test "WorkerSupervisor heartbeat recovery respects max_missed and resets on HeartbeatOk" {
  let hb = @workers.HeartbeatSpec(
    interval=@lander_core.TimeLimit::millis(20),
    max_missed=2,
  )
  let spec = @workers.WorkerSpec(
    restart_budget=@workers.RestartBudget(
      max_restarts=@workers.RestartCount(3),
      window=@lander_core.TimeLimit::seconds(60),
      backoff=[@lander_core.TimeLimit::millis(50)],
    ),
    heartbeat=hb,
  )
  // Drive to Ready state.
  let c1 = @workers.CallId::first()
  let sup = @workers.WorkerSupervisor(spec~)
  let (sup, _) = sup.step(
    CallArrived(call_id=c1, priority=Interactive, now=@workers.WorkerTime(100L)),
  )
  let (sup, _) = sup.step(HandshakeOk(now=@workers.WorkerTime(110L)))
  let (sup, _) = sup.step(
    CallFinished(call_id=c1, now=@workers.WorkerTime(120L)),
  )
  assert_true(sup.state() is Ready(..))
  assert_eq(sup.missed_heartbeats(), 0)

  // First miss increments counter without killing.
  let (sup, a1) = sup.step(
    HeartbeatMissed(reason="timeout-1", now=@workers.WorkerTime(140L)),
  )
  assert_eq(a1, [])
  assert_eq(sup.missed_heartbeats(), 1)
  assert_true(sup.state() is Ready(..))

  // HeartbeatOk resets missed counter.
  let (sup, a2) = sup.step(HeartbeatOk)
  assert_eq(a2, [])
  assert_eq(sup.missed_heartbeats(), 0)

  // Two consecutive misses kill the session and record one failure against budget.
  let (sup, a3) = sup.step(
    HeartbeatMissed(reason="timeout-2", now=@workers.WorkerTime(160L)),
  )
  assert_eq(a3, [])
  assert_eq(sup.missed_heartbeats(), 1)
  let (sup, a4) = sup.step(
    HeartbeatMissed(reason="timeout-3", now=@workers.WorkerTime(180L)),
  )
  assert_eq(a4, [KillWorker, RecordUnexpectedExit(reason="timeout-3")])
  assert_eq(sup.missed_heartbeats(), 0)
  assert_eq(sup.state(), Backoff(until=@workers.WorkerTime(230L)))
  assert_eq(sup.restart_timestamps(), [@workers.WorkerTime(180L)])

  // Default spec with heartbeat=None ignores HeartbeatMissed.
  let def_sup = @workers.WorkerSupervisor()
  let (def_sup, _) = def_sup.step(
    CallArrived(call_id=c1, priority=Interactive, now=@workers.WorkerTime(100L)),
  )
  let (def_sup, _) = def_sup.step(HandshakeOk(now=@workers.WorkerTime(110L)))
  let (def_sup, _) = def_sup.step(
    CallFinished(call_id=c1, now=@workers.WorkerTime(120L)),
  )
  let (def_sup, da) = def_sup.step(
    HeartbeatMissed(reason="ignored", now=@workers.WorkerTime(140L)),
  )
  assert_eq(da, [])
  assert_true(def_sup.state() is Ready(..))
}
