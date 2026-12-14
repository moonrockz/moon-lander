///|
#derive(Eq, Debug)
priv enum ManagedRequest {
  Hold(Int32)
  ReadValue(Int32)
  FailCall
}

///|
/// A worker always replies with its slot. Hold keeps a session busy until
/// the test explicitly releases the named call or the pool kills the session.
priv struct ManagedProbe {
  started : Array[Int32]
  calls : Array[(Int32, ManagedRequest)]
  killed : Array[Int32]
  closed : Array[Int32]
  released : Map[Int32, Bool]
  changed : @runtime.Cond
  observations : Array[@workers.PoolMetrics]
  mut submitted : Int32
}

///|
fn ManagedProbe::ManagedProbe() -> ManagedProbe {
  {
    started: [],
    calls: [],
    killed: [],
    closed: [],
    released: {},
    changed: @runtime.Cond(),
    observations: [],
    submitted: 0,
  }
}

///|
fn ManagedProbe::session(
  self : ManagedProbe,
  slot : @workers.Slot,
  initialize? : async (@workers.Slot) -> Result[Unit, String] noraise,
) -> @workers.Session[ManagedRequest, Int32] {
  let index = slot.to_int()
  self.started.push(index)
  let exited = Ref(false)
  let exit = fn(events : Array[Int32]) {
    events.push(index)
    exited.val = true
    self.changed.broadcast()
  }
  @workers.Session(
    initialize=() => {
      match initialize {
        None => Ok(())
        Some(init) => init(slot)
      }
    },
    invoke=(_, request) => {
      self.calls.push((index, request))
      self.changed.broadcast()
      match request {
        FailCall => Err("broken session")
        ReadValue(_) => Ok(index)
        Hold(id) => {
          while !exited.val && !self.released.contains(id) {
            self.changed.wait()
          }
          Ok(index)
        }
      }
    },
    close=() => exit(self.closed),
    kill=() => exit(self.killed),
    wait_exit=() => {
      while !exited.val {
        self.changed.wait()
      }
      0
    },
  )
}

///|
fn ManagedProbe::pool(
  self : ManagedProbe,
  group : @runtime.TaskGroup,
  sizing~ : @workers.PoolSizing = Fixed(@workers.PoolSize::default()),
  initialize? : async (@workers.Slot) -> Result[Unit, String] noraise,
  pending~ : Int32 = 4,
  spec~ : @workers.WorkerSpec = @workers.WorkerSpec::default(),
  dispatch~ : @workers.DispatchPolicy[ManagedRequest] = FirstAvailable,
  coalesce? : (ManagedRequest, ManagedRequest) -> Bool,
) -> @workers.ManagedPool[ManagedRequest, Int32] raise {
  @workers.ManagedPool::start(
    launch=task => group.spawn_bg(task, no_wait=true),
    sizing~,
    driver=slot => Ok(self.session(slot, initialize?)),
    spec~,
    dispatch~,
    limits=@workers.QueueLimits(pending~, waiters=1),
    coalesce?,
    measure=metrics => {
      self.observations.push(metrics)
      if metrics.reason is Submitted {
        self.submitted += 1
      }
      self.changed.broadcast()
    },
  )
}

///|
async fn ManagedProbe::await_calls(
  self : ManagedProbe,
  n : Int32,
) -> Unit noraise {
  while self.calls.length() < n {
    self.changed.wait()
  }
}

///|
async fn ManagedProbe::await_submitted(
  self : ManagedProbe,
  n : Int32,
) -> Unit noraise {
  while self.submitted < n {
    self.changed.wait()
  }
}

///|
fn ManagedProbe::release(self : ManagedProbe, id : Int32) -> Unit {
  self.released[id] = true
  self.changed.broadcast()
}

///|
/// Cancel the consumer of the slow job. Its worker must still remain busy.
/// The other worker takes interactive work first and then both batch calls.
pub async fn managed_first_available() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, sizing=Fixed(@workers.PoolSize(2)))
    assert_true(probe.started.is_empty())
    @runtime.with_task_group(callers => {
      let slow = callers.spawn(() => {
        Ok(pool.call(Batch, Hold(1))) catch {
          err => Err(err)
        }
      })
      probe.await_calls(1)
      slow.cancel()
    })
    let fast = group.spawn(() => pool.call(Batch, Hold(2)))
    probe.await_calls(2)
    let first = probe.calls[0].0
    let next = probe.calls[1].0
    assert_true(first != next)
    let batch = group.spawn(() => pool.call(Batch, ReadValue(3)))
    probe.await_submitted(3)
    let later = group.spawn(() => pool.call(Batch, ReadValue(4)))
    probe.await_submitted(4)
    let urgent = group.spawn(() => pool.call(Interactive, ReadValue(5)))
    probe.await_submitted(5)
    assert_eq(pool.metrics().pending, 3)
    assert_eq(pool.metrics().ready, 0)
    probe.release(2)
    assert_eq(fast.wait(), next)
    assert_eq(urgent.wait(), next)
    assert_eq(batch.wait(), next)
    assert_eq(later.wait(), next)
    assert_eq(probe.calls, [
      (first, Hold(1)),
      (next, Hold(2)),
      (next, ReadValue(5)),
      (next, ReadValue(3)),
      (next, ReadValue(4)),
    ])
    probe.release(1)
    pool.shutdown()
    assert_eq(probe.started.length(), 2)
    assert_eq(probe.killed.length() + probe.closed.length(), 2)
  })
}

///|
pub async fn managed_admission() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, pending=1)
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
    probe.await_submitted(2)
    assert_true(
      (Ok(pool.call(Batch, ReadValue(3))) catch { err => Err(err) })
      is Err(Overloaded),
    )
    let admission = @workers.Deadline::after(@lander_core.TimeLimit::millis(20))
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::seconds(60))
    assert_true(
      (Ok(
        pool.call(
          Batch,
          ReadValue(4),
          admission=WaitUntil(admission),
          deadline~,
        ),
      ) catch {
        err => Err(err)
      })
      is Err(Expired(Admission)),
    )
    assert_eq(pool.metrics().waiting, 0)
    assert_true(probe.observations.any(snapshot => snapshot.reason is Rejected))
    assert_true(
      probe.observations.any(snapshot => {
        snapshot.reason is DeadlineExpired(Admission)
      }),
    )
    let waiter = group.spawn(() => {
      Ok(pool.call(Batch, ReadValue(5), admission=Suspend)) catch {
        err => Err(err)
      }
    })
    while pool.metrics().waiting == 0 {
      @runtime.pause()
    }
    assert_true(
      (Ok(pool.call(Batch, ReadValue(6), admission=Suspend)) catch {
        err => Err(err)
      })
      is Err(Overloaded),
    )
    assert_eq(pool.metrics().pending, 1)
    assert_eq(pool.metrics().waiting, 1)
    pool.shutdown()
    assert_true(waiter.wait() is Err(Stopping))
    assert_true(queued.wait() is Err(Stopping))
    ignore(active.wait())
    assert_eq(pool.metrics().waiting, 0)
    assert_eq(pool.metrics().pending, 0)
    assert_eq(probe.calls, [(0, Hold(1))])
    assert_eq(probe.killed.length() + probe.closed.length(), 1)
    pool.shutdown()
    assert_true(
      (Ok(pool.call(Batch, ReadValue(7))) catch { err => Err(err) })
      is Err(Stopping),
    )
  })
}

///|
/// Distinct keys deliberately collide. A coalescing predicate that accepts
/// every pair of reads must still respect key equality and priority.
pub async fn managed_coalescing() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, dispatch=Keyed(_ => 0UL, (x, y) => x == y), coalesce=(
      x,
      y,
    ) => x is ReadValue(_) && y is ReadValue(_))
    let held = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let first = group.spawn(() => pool.call(Batch, ReadValue(2)))
    probe.await_submitted(2)
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(20))
    assert_true(
      (Ok(pool.call(Batch, ReadValue(2), deadline~)) catch { err => Err(err) })
      is Err(Expired(Queued)),
    )
    assert_eq(pool.metrics().pending, 1)
    assert_true(
      probe.observations.any(snapshot => {
        snapshot.reason is DeadlineExpired(Queued)
      }),
    )
    @runtime.with_task_group(callers => {
      let cancelled = callers.spawn(() => {
        Ok(pool.call(Batch, ReadValue(2))) catch {
          err => Err(err)
        }
      })
      probe.await_submitted(4)
      assert_eq(pool.metrics().pending, 2)
      cancelled.cancel()
    })
    assert_eq(pool.metrics().pending, 1)
    let same = group.spawn(() => pool.call(Batch, ReadValue(2)))
    probe.await_submitted(5)
    let different = group.spawn(() => pool.call(Batch, ReadValue(3)))
    probe.await_submitted(6)
    let urgent = group.spawn(() => pool.call(Interactive, ReadValue(2)))
    probe.await_submitted(7)
    assert_eq(pool.metrics().pending, 4)
    assert_true(
      (Ok(pool.call(Batch, ReadValue(2))) catch { err => Err(err) })
      is Err(Overloaded),
    )
    probe.release(1)
    assert_eq(held.wait(), 0)
    assert_eq(first.wait(), 0)
    assert_eq(same.wait(), 0)
    assert_eq(different.wait(), 0)
    assert_eq(urgent.wait(), 0)
    assert_eq(probe.calls, [
      (0, Hold(1)),
      (0, ReadValue(2)),
      (0, ReadValue(2)),
      (0, ReadValue(3)),
    ])
    assert_eq(pool.metrics().pending, 0)
    pool.shutdown()
  })
}

///|
pub async fn managed_restart() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let spec = @workers.WorkerSpec(
      restart_budget=@workers.RestartBudget(
        max_restarts=@workers.RestartCount(4),
        window=@lander_core.TimeLimit::seconds(60),
        backoff=ReadOnlyArray::from_array([@lander_core.TimeLimit::millis(5)]),
      ),
      call_timeout=@lander_core.TimeLimit::millis(200),
    )
    let pool = probe.pool(group, spec~)
    assert_eq(pool.call(Batch, ReadValue(0)), 0)
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(50))
    assert_true(
      (Ok(pool.call(Batch, Hold(1), deadline~)) catch { err => Err(err) })
      is Err(Expired(Execution)),
    )
    assert_eq(pool.call(Batch, ReadValue(2)), 0)
    assert_eq(probe.killed, [0])
    assert_true(
      probe.observations.any(snapshot => {
        snapshot.reason is DeadlineExpired(Execution)
      }),
    )
    assert_true(
      (Ok(pool.call(Batch, FailCall)) catch { err => Err(err) })
      is Err(WorkerFailed("broken session")),
    )
    assert_eq(pool.call(Batch, ReadValue(3)), 0)
    assert_true(
      (Ok(pool.call(Batch, Hold(4))) catch { err => Err(err) })
      is Err(TimedOut(_)),
    )
    assert_eq(pool.call(Batch, ReadValue(5)), 0)
    // The existing supervisor escalates on the failure at the limit.
    assert_true(
      (Ok(pool.call(Batch, FailCall)) catch { err => Err(err) })
      is Err(WorkerFailed("broken session")),
    )
    assert_true(
      (Ok(pool.call(Batch, ReadValue(6))) catch { err => Err(err) })
      is Err(RestartBudgetExhausted),
    )
    assert_eq(pool.metrics().pending, 0)
    pool.shutdown()
    assert_eq(probe.calls, [
      (0, ReadValue(0)),
      (0, Hold(1)),
      (0, ReadValue(2)),
      (0, FailCall),
      (0, ReadValue(3)),
      (0, Hold(4)),
      (0, ReadValue(5)),
      (0, FailCall),
    ])
    assert_eq(probe.started, [0, 0, 0, 0])
    assert_eq(probe.closed.length() + probe.killed.length(), 4)
  })
}

///|
/// No queued read should survive its last recipient. An equivalent request
/// arriving after dispatch must get a new invocation and its own permit.
pub async fn managed_cancelled_reads() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, pending=2, coalesce=(a, b) => a == b)
    let active = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    @runtime.with_task_group(callers => {
      let read = async fn() {
        Ok(pool.call(Batch, ReadValue(2))) catch {
          err => Err(err)
        }
      }
      let first = callers.spawn(read)
      let second = callers.spawn(read)
      probe.await_submitted(3)
      assert_eq(pool.metrics().pending, 2)
      first.cancel()
      second.cancel()
    })
    assert_eq(pool.metrics().pending, 0)
    let subsequent = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_submitted(4)
    assert_eq(pool.metrics().pending, 1)
    probe.release(1)
    assert_eq(active.wait(), 0)
    assert_eq(subsequent.wait(), 0)
    assert_eq(probe.calls, [(0, Hold(1)), (0, Hold(1))])
    assert_eq(pool.metrics().pending, 0)
    pool.shutdown()
  })
}

///|
/// The release and the queued request share a deadline. Under virtual time
/// the release occurs exactly at the deadline, regardless of timer ordering.
pub async fn managed_at_dispatch() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, pending=1)
    let active = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let budget = @lander_core.TimeLimit::millis(30)
    let deadline = @workers.Deadline::after(budget)
    group.spawn_bg(() => {
      while !deadline.expired() {
        @runtime.sleep(deadline.remaining_ms())
      }
      probe.release(1)
    })
    assert_true(
      (Ok(pool.call(Batch, ReadValue(2), deadline~)) catch { err => Err(err) })
      is Err(Expired(Queued)),
    )
    assert_eq(active.wait(), 0)
    assert_eq(pool.call(Batch, ReadValue(3)), 0)
    assert_eq(probe.calls, [(0, Hold(1)), (0, ReadValue(3))])
    assert_eq(probe.started, [0])
    assert_eq(probe.killed, [])
    pool.shutdown()
  })
}

///|
/// Admission capacity passes to a blocked producer when a call dispatches.
/// With coalescing disabled, equal reads produce separate invocations.
pub async fn managed_resume() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, pending=1)
    let held = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let queued = group.spawn(() => pool.call(Batch, Hold(2)))
    probe.await_submitted(2)
    let waiting = group.spawn(() => pool.call(Batch, Hold(2), admission=Suspend))
    while pool.metrics().waiting == 0 {
      @runtime.pause()
    }
    probe.release(1)
    probe.await_submitted(3)
    probe.await_calls(2)
    assert_eq(pool.metrics().pending, 1)
    assert_eq(pool.metrics().waiting, 0)
    assert_eq(probe.calls, [(0, Hold(1)), (0, Hold(2))])
    probe.release(2)
    assert_eq(held.wait(), 0)
    assert_eq(queued.wait(), 0)
    assert_eq(waiting.wait(), 0)
    assert_eq(pool.metrics().pending, 0)
    assert_eq(probe.calls, [(0, Hold(1)), (0, Hold(2)), (0, Hold(2))])
    pool.shutdown()
  })
}

///|
/// A deadline applies to initialization. Expiry must not spend a restart or
/// permit expired work to run after the late handshake succeeds.
pub async fn managed_slow_start() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let ready = Ref(false)
    let pool = probe.pool(group, pending=1, initialize=_ => {
      while !ready.val {
        probe.changed.wait()
      }
      Ok(())
    })
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(50))
    assert_true(
      (Ok(pool.call(Batch, ReadValue(1), deadline~)) catch { err => Err(err) })
      is Err(Expired(Queued)),
    )
    assert_eq(probe.started, [0])
    assert_eq(pool.metrics().pending, 0)
    assert_eq(pool.metrics().ready, 0)
    ready.val = true
    probe.changed.broadcast()
    assert_eq(pool.call(Batch, ReadValue(2)), 0)
    pool.shutdown()
    assert_eq(probe.started, [0])
    assert_eq(probe.calls, [(0, ReadValue(2))])
    assert_eq(probe.closed, [0])
    assert_eq(probe.killed, [])
  })
}

///|
/// A shared invocation may outlive a recipient with a shorter budget.
pub async fn managed_shared_deadline() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, coalesce=(a, b) => a == b)
    let active = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    let patient = group.spawn(() => pool.call(Batch, Hold(2)))
    probe.await_submitted(2)
    let expiring = group.spawn(() => {
      let deadline = @workers.Deadline::after(
        @lander_core.TimeLimit::millis(50),
      )
      Ok(pool.call(Batch, Hold(2), deadline~)) catch {
        err => Err(err)
      }
    })
    probe.await_submitted(3)
    probe.release(1)
    probe.await_calls(2)
    assert_true(expiring.wait() is Err(Expired(Execution)))
    assert_eq(pool.metrics().pending, 0)
    assert_eq(pool.metrics().ready, 0)
    probe.release(2)
    assert_eq(active.wait(), 0)
    assert_eq(patient.wait(), 0)
    assert_eq(probe.calls, [(0, Hold(1)), (0, Hold(2))])
    assert_eq(probe.killed, [])
    pool.shutdown()
  })
}

///|
/// Once the long-lived recipient leaves, expiry of the remaining reader
/// must retire the running session even though the transport had more time.
pub async fn managed_last_expiry() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(group, coalesce=(a, b) => a == b)
    let active = group.spawn(() => pool.call(Batch, Hold(1)))
    probe.await_calls(1)
    @runtime.with_task_group(readers => {
      let patient = readers.spawn(() => {
        Ok(pool.call(Batch, Hold(2))) catch {
          err => Err(err)
        }
      })
      probe.await_submitted(2)
      let deadline = @workers.Deadline::after(
        @lander_core.TimeLimit::millis(100),
      )
      let short = readers.spawn(() => {
        Ok(pool.call(Batch, Hold(2), deadline~)) catch {
          err => Err(err)
        }
      })
      probe.await_submitted(3)
      probe.release(1)
      probe.await_calls(2)
      patient.cancel()
      assert_true(short.wait() is Err(Expired(Execution)))
    })
    assert_eq(active.wait(), 0)
    let killed = @runtime.with_timeout_opt(1000, () => {
      while probe.killed.is_empty() {
        probe.changed.wait()
      }
    })
    assert_true(killed is Some(_))
    assert_eq(probe.calls, [(0, Hold(1)), (0, Hold(2))])
    pool.shutdown()
  })
}

///|
/// A temporary worker cannot silently retry its own failed startup.
pub async fn managed_temporary_start() -> Unit {
  @runtime.with_task_group(group => {
    let probe = ManagedProbe()
    let pool = probe.pool(
      group,
      sizing=Fixed(@workers.PoolSize(2)),
      spec=@workers.WorkerSpec(restart_policy=Temporary),
      initialize=_ => {
        if probe.started.length() == 1 {
          Err("first startup refused")
        } else {
          Ok(())
        }
      },
    )
    let result = Ok(pool.call(Batch, ReadValue(1))) catch { err => Err(err) }
    assert_true(result is Err(WorkerFailed("first startup refused")))
    assert_eq(probe.started.length(), 1)
    assert_true(probe.calls.is_empty())
    ignore(pool.call(Batch, ReadValue(2)))
    assert_eq(probe.calls.length(), 1)
    pool.shutdown()
  })
}

///|
/// Repeated abnormal exits while a session is Ready must consume the slot's
/// restart budget instead of looping without backoff or escalation.
pub async fn managed_idle_exit_budget() -> Unit {
  @runtime.with_task_group(group => {
    let started : Array[Int32] = []
    let crashes : Array[@runtime.Cond] = []
    let crashed : Array[Bool] = []
    let ready = @runtime.Cond()
    let mut unexpected_exits = 0
    let pool = @workers.ManagedPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      sizing=Fixed(@workers.PoolSize(1)),
      driver=slot => {
        let index = slot.to_int()
        let generation = started.length()
        started.push(index)
        let trigger = @runtime.Cond()
        crashes.push(trigger)
        crashed.push(false)
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, _) => Ok(index),
            close=() => {
              crashed[generation] = true
              trigger.broadcast()
            },
            kill=() => {
              crashed[generation] = true
              trigger.broadcast()
            },
            wait_exit=() => {
              while !crashed[generation] {
                trigger.wait()
              }
              1
            },
          ),
        )
      },
      spec=@workers.WorkerSpec(
        restart_budget=@workers.RestartBudget(
          max_restarts=@workers.RestartCount(2),
          window=@lander_core.TimeLimit::seconds(60),
          backoff=[@lander_core.TimeLimit::millis(10)],
        ),
      ),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=2, waiters=1),
      observe=event => {
        if event is UnexpectedExit(_, _) {
          unexpected_exits += 1
          ready.broadcast()
        }
      },
    )
    // First call starts session 0 and returns it to Ready.
    assert_eq(pool.call(Batch, ReadValue(1)), 0)
    assert_eq(started.length(), 1)
    crashed[0] = true
    crashes[0].broadcast()
    while unexpected_exits < 1 || pool.metrics().ready > 0 {
      if unexpected_exits < 1 {
        ready.wait()
      } else {
        @runtime.pause()
      }
    }
    // Second call waits through backoff, starts session 1, and returns it to Ready.
    assert_eq(pool.call(Batch, ReadValue(2)), 0)
    assert_eq(started.length(), 2)
    crashed[1] = true
    crashes[1].broadcast()
    while unexpected_exits < 2 || pool.metrics().ready > 0 {
      if unexpected_exits < 2 {
        ready.wait()
      } else {
        @runtime.pause()
      }
    }
    // Budget of 2 restarts is now exhausted; the next call fails without spawning a 3rd session.
    let result = Ok(pool.call(Batch, ReadValue(3))) catch { err => Err(err) }
    assert_true(result is Err(RestartBudgetExhausted))
    assert_eq(started.length(), 2)
    pool.shutdown()
  })
}
