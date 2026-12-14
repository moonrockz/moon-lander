///|
test "deadlines expire at the boundary and admission can only shorten a budget" {
  let earlier : Deadline = { at: 5L, }
  let later : Deadline = { at: 10L, }
  assert_eq(earlier.remaining_at(4L), 1)
  assert_eq(earlier.remaining_at(5L), 0)
  assert_eq(earlier.remaining_at(6L), 0)
  assert_eq(earlier.remaining_at(@int64.MIN_VALUE), 2147483647)
  assert_eq(
    AdmissionPolicy::WaitUntil(earlier).cutoff(Some(later)),
    Some(earlier),
  )
  assert_eq(
    AdmissionPolicy::WaitUntil(later).cutoff(Some(earlier)),
    Some(earlier),
  )
  assert_eq(AdmissionPolicy::WaitUntil(later).cutoff(None), Some(later))
  assert_eq(AdmissionPolicy::Suspend.cutoff(Some(later)), Some(later))
  assert_eq(AdmissionPolicy::Reject.cutoff(None), None)
}

///|
#cfg(any(target="native", target="js", target="wasm"))
async test "a new caller cannot bypass the signalled head of the waiter FIFO" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=2))
  let held = gate.acquire(Reject, None)
  let order = []
  @runtime.with_task_group(group => {
    for i in 1..<=2 {
      group.spawn_bg(() => {
        let permit = gate.acquire(Suspend, None)
        order.push(i)
        permit.release()
        permit.release()
      })
      while gate.waiting() < i {
        @runtime.pause()
      }
    }
    assert_true(
      (Ok(gate.acquire(Suspend, None)) catch { err => Err(err) })
      is Err(Overloaded),
    )
    held.release()
    assert_true(
      (Ok(gate.acquire(Reject, None)) catch { err => Err(err) })
      is Err(Overloaded),
    )
  })
  assert_eq(order, [1, 2])
  assert_eq(gate.waiting(), 0)
  assert_eq(gate.pending(), 0)
}

///|
#cfg(any(target="native", target="js", target="wasm"))
async test "cancellation after wake hands the free permit to the next producer" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=2))
  let held = gate.acquire(Reject, None)
  let admitted = []
  @runtime.with_task_group(group => {
    let first = group.spawn(() => {
      let p = gate.acquire(Suspend, None) catch {
        Cancelled => return
        err => raise err
      }
      admitted.push(1)
      p.release()
    })
    while gate.waiting() < 1 {
      @runtime.pause()
    }
    let second = group.spawn(() => {
      let p = gate.acquire(Suspend, None)
      admitted.push(2)
      p.release()
    })
    while gate.waiting() < 2 {
      @runtime.pause()
    }
    held.release()
    first.cancel()
    second.wait()
  })
  assert_eq(admitted, [2])
  assert_eq(gate.waiting(), 0)
  assert_eq(gate.pending(), 0)
}

///|
#cfg(any(target="native", target="js", target="wasm"))
async test "WaitUntil and a request deadline release expired waiters without a permit" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=1))
  let held = gate.acquire(Reject, None)
  let budget = @lander_core.TimeLimit::millis(10)
  let limit = Deadline::after(budget)
  assert_true(
    (Ok(gate.acquire(WaitUntil(limit), None)) catch { err => Err(err) })
    is Err(Expired(Admission)),
  )
  assert_eq(gate.waiting(), 0)
  let request = Deadline::after(budget)
  assert_true(
    (Ok(gate.acquire(Suspend, Some(request))) catch { err => Err(err) })
    is Err(Expired(Admission)),
  )
  assert_eq(gate.waiting(), 0)
  assert_eq(gate.pending(), 1)
  held.release()
  let expired : Deadline = { at: @runtime.now(), }
  assert_true(
    (Ok(gate.acquire(Reject, Some(expired))) catch { err => Err(err) })
    is Err(Expired(Admission)),
  )
  gate.acquire(Reject, None).release()
  assert_eq(gate.pending(), 0)
}

///|
#cfg(any(target="native", target="js", target="wasm"))
async test "shutdown wakes blocked and signalled producers and seals admission" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=2))
  let held = gate.acquire(Reject, None)
  @runtime.with_task_group(group => {
    let deadline = Deadline::after(@lander_core.TimeLimit::seconds(60))
    for policy in [AdmissionPolicy::WaitUntil(deadline), Suspend] {
      group.spawn_bg(() => {
        assert_true(
          (Ok(gate.acquire(policy, None)) catch { err => Err(err) })
          is Err(Stopping),
        )
      })
    }
    while gate.waiting() < 2 {
      @runtime.pause()
    }
    held.release()
    gate.close()
    gate.close()
  })
  assert_true(
    (Ok(gate.acquire(Reject, None)) catch { err => Err(err) }) is Err(Stopping),
  )
  assert_eq(gate.waiting(), 0)
  assert_eq(gate.pending(), 0)
}

///|
#cfg(any(target="native", target="js", target="wasm"))
async test "a timed waiter can take an available permit and a later waiter can cancel" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=2))
  let held = gate.acquire(Reject, None)
  @runtime.with_task_group(group => {
    let deadline = Deadline::after(@lander_core.TimeLimit::seconds(60))
    let first = group.spawn(() => gate.acquire(WaitUntil(deadline), None))
    while gate.waiting() < 1 {
      @runtime.pause()
    }
    @runtime.with_task_group(callers => {
      let second = callers.spawn(() => {
        Ok(gate.acquire(Suspend, Some(deadline))) catch {
          err => Err(err)
        }
      })
      while gate.waiting() < 2 {
        @runtime.pause()
      }
      second.cancel()
    })
    assert_eq(gate.waiting(), 1)
    held.release()
    let permit = first.wait()
    assert_eq(gate.pending(), 1)
    assert_eq(gate.waiting(), 0)
    permit.release()
    assert_eq(gate.pending(), 0)
  })
}
