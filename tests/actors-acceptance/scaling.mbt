///|
/// The two FNV-1a example keys from the rendezvous selection tests. When
/// slot one joins, atlas moves there and luna stays on slot zero.
#derive(Eq)
priv enum ProjectKey {
  Atlas
  Luna
}

///|
fn project_key(request : ManagedRequest) -> ProjectKey {
  match request {
    Hold(n) | ReadValue(n) => if n % 2 == 1 { Atlas } else { Luna }
    FailCall => Luna
  }
}

///|
fn project_dispatch() -> @workers.DispatchPolicy[ManagedRequest] {
  Keyed(
    request => {
      match project_key(request) {
        Atlas => 0x890c8c80c57b984cUL
        Luna => 0xb1ba25adf2988067UL
      }
    },
    (a, b) => project_key(a) == project_key(b),
  )
}

///|
fn scaling_policy(idle? : @lander_core.TimeLimit) -> @workers.PoolSizing raise {
  Elastic(
    @workers.ElasticPolicy(
      minimum=@workers.PoolSize(1),
      maximum=@workers.PoolSize(2),
      threshold=@lander_core.TimeLimit::millis(10),
      cooldown=@lander_core.TimeLimit::millis(20),
      idle=idle.unwrap_or(@lander_core.TimeLimit::seconds(30)),
    ),
  )
}

///|
async fn ManagedProbe::await_event(
  self : ManagedProbe,
  matches : (@workers.PoolEvent) -> Bool,
) -> @workers.PoolMetrics noraise {
  let mut offset = 0
  while offset == self.observations.length() ||
        !matches(self.observations[offset].reason) {
    if offset == self.observations.length() {
      self.changed.wait()
    } else {
      offset += 1
    }
  }
  self.observations[offset]
}

///|
/// An atlas call is still running on slot zero when growth moves the key.
/// Keep a batch, an interactive read and a cancelled read behind the fence.
pub async fn scaling_handoff() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(
      group,
      sizing=scaling_policy(),
      dispatch=project_dispatch(),
      pending=6,
    )
    let held = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let batch = group.spawn(() => pool.call(Batch, ReadValue(3)))
    probe.await_submitted(2)
    let stable = group.spawn(() => pool.call(Batch, ReadValue(2)))
    probe.await_submitted(3)
    let urgent = group.spawn(() => pool.call(Interactive, ReadValue(5)))
    probe.await_submitted(4)
    @runtime.with_task_group(callers => {
      let cancelled = callers.spawn(() => {
        Ok(pool.call(Batch, ReadValue(7))) catch {
          err => Err(err)
        }
      })
      probe.await_submitted(5)
      let joined = probe.await_event(event => event is Grew(_))
      assert_eq(joined.slots, 2)
      cancelled.cancel()
    })
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(40))
    assert_true(
      (Ok(pool.call(Interactive, ReadValue(9), deadline~)) catch {
        err => Err(err)
      })
      is Err(Expired(Queued)),
    )
    assert_eq(pool.metrics().pending, 3)
    assert_eq(probe.calls, [(0, Hold(1))])
    probe.release(1)
    assert_eq(held.wait(), 0)
    assert_eq(stable.wait(), 0)
    assert_eq(urgent.wait(), 1)
    assert_eq(batch.wait(), 1)
    let moved = probe.calls.filter(call => call.0 == 1)
    assert_eq(moved, [(1, ReadValue(5)), (1, ReadValue(3))])
    assert_eq(probe.calls.length(), 4)
    assert_eq(pool.metrics().pending, 0)
    pool.shutdown()
    assert_eq(probe.closed.length() + probe.killed.length(), 2)
  })
}

///|
pub async fn scaling_hot_key() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(
      group,
      sizing=scaling_policy(),
      dispatch=project_dispatch(),
    )
    let held = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(60))
    assert_true(
      (Ok(pool.call(Interactive, ReadValue(3), deadline~)) catch {
        err => Err(err)
      })
      is Err(Expired(Queued)),
    )
    assert_eq(pool.metrics().slots, 1)
    assert_eq(probe.started, [0])
    assert_eq(probe.calls, [(0, Hold(1))])
    probe.release(1)
    assert_eq(held.wait(), 0)
    assert_eq(pool.call(Batch, ReadValue(5)), 0)
    pool.shutdown()
  })
}

///|
pub async fn scaling_rollback() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(
      group,
      sizing=scaling_policy(),
      dispatch=project_dispatch(),
      initialize=slot => {
        if slot.to_int() == 1 {
          Err("failed startup")
        } else {
          Ok(())
        }
      },
    )
    let held = group.spawn(() => pool.call(Batch, Hold(2)))
    probe.await_calls(1)
    let original = pool.metrics().revision
    let queued = group.spawn(() => pool.call(Batch, ReadValue(1)))
    let failed = probe.await_event(event => event is StartupFailed(_))
    assert_eq(failed.slots, 1)
    assert_eq(failed.revision, original)
    assert_eq(probe.calls, [(0, Hold(2))])
    probe.release(2)
    assert_eq(held.wait(), 0)
    assert_eq(queued.wait(), 0)
    assert_eq(probe.calls, [(0, Hold(2)), (0, ReadValue(1))])
    assert_eq(pool.metrics().slots, 1)
    assert_eq(pool.metrics().pending, 0)
    pool.shutdown()
    assert_eq(probe.started, [0, 1])
    assert_eq(probe.closed.length() + probe.killed.length(), 2)
  })
}

///|
/// Independent jobs may grow without a key. Keep the original slot busy so
/// the only retirement candidate is the worker that took the second job.
pub async fn scaling_retirement() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(
      group,
      sizing=scaling_policy(idle=@lander_core.TimeLimit::millis(30)),
    )
    let held = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    assert_eq(pool.call(Batch, ReadValue(2)), 1)
    let joined = probe.await_event(event => event is Grew(_))
    assert_eq(joined.slots, 2)
    let retired = probe.await_event(event => event is Removed(_))
    assert_eq(retired.slots, 1)
    assert_true(retired.revision > joined.revision)
    assert_eq(pool.call(Interactive, ReadValue(3)), 1)
    assert_eq(probe.closed, [1])
    assert_eq(probe.started, [0, 1, 1])
    assert_eq(probe.calls, [(0, Hold(1)), (1, ReadValue(2)), (1, ReadValue(3))])
    probe.release(1)
    assert_eq(held.wait(), 0)
    pool.shutdown()
    assert_eq(probe.closed.length() + probe.killed.length(), 3)
  })
}

///|
pub async fn scaling_shutdown() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let starting = Ref(false)
    let pool = probe.pool(group, sizing=scaling_policy(), pending=1, initialize=slot => {
      if slot.to_int() == 1 {
        starting.val = true
        probe.changed.broadcast()
        while starting.val {
          probe.changed.wait()
        }
      }
      Ok(())
    })
    let active = group.spawn(() => {
      Ok(pool.call(Batch, Hold(1))) catch {
        err => Err(err)
      }
    })
    probe.await_calls(1)
    let queued = group.spawn(() => {
      Ok(pool.call(Batch, ReadValue(2))) catch {
        err => Err(err)
      }
    })
    while !starting.val {
      probe.changed.wait()
    }
    assert_eq(pool.metrics().slots, 1)
    assert_eq(pool.metrics().pending, 1)
    pool.shutdown()
    starting.val = false
    probe.changed.broadcast()
    ignore(active.wait())
    assert_true(queued.wait() is Err(Stopping))
    assert_eq(probe.started, [0, 1])
    assert_eq(probe.closed.length() + probe.killed.length(), 2)
    assert_eq(probe.calls, [(0, Hold(1))])
    assert_eq(pool.metrics().pending, 0)
    assert_true(
      (Ok(pool.call(Batch, ReadValue(3))) catch { err => Err(err) })
      is Err(Stopping),
    )
  })
}

///|
/// Contending keys can separate while the original slot still initializes.
pub async fn scaling_cold_contention() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let ready = Ref(false)
    let pool = probe.pool(
      group,
      sizing=scaling_policy(),
      dispatch=project_dispatch(),
      initialize=slot => {
        while slot.to_int() == 0 && !ready.val {
          probe.changed.wait()
        }
        Ok(())
      },
    )
    let first = group.spawn(() => pool.call(Batch, ReadValue(2)))
    probe.await_submitted(1)
    assert_eq(pool.call(Interactive, ReadValue(1)), 1)
    assert_eq(probe.calls, [(1, ReadValue(1))])
    ready.val = true
    probe.changed.broadcast()
    assert_eq(first.wait(), 0)
    pool.shutdown()
    assert_eq(probe.closed.length(), 2)
  })
}
