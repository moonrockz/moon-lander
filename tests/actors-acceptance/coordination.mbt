///|
fn make_branch(
  name : String,
  payload : Int32,
) -> @coordination.Branch[Int32] raise {
  { id: @coordination.BranchId::parse(name), payload, }
}

///|
/// Six branches with a concurrency limit of two run at most two at a time and
/// return entries in original branch submission order.
pub async fn coordination_concurrency_and_order() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("b0", 0),
      make_branch("b1", 1),
      make_branch("b2", 2),
      make_branch("b3", 3),
      make_branch("b4", 4),
      make_branch("b5", 5),
    ],
  )
  let limit = @coordination.FanOutLimit::from_int(2)
  let mut active = 0
  let mut peak = 0
  let ready = @runtime.Cond()
  let mut release_even = false
  let report = @coordination.scatter_gather(branches, policy=All, limit~, invoke=async fn(
    _,
    value,
    _,
  ) -> Result[Int32, String] noraise {
    active += 1
    if active > peak {
      peak = active
    }
    defer {
      active -= 1
    }
    // Make odd branches settle ahead of even branches without sleeps.
    if value % 2 == 0 {
      while !release_even {
        ready.wait()
      }
    } else {
      release_even = true
      ready.broadcast()
    }
    Ok(value * 10)
  })
  assert_eq(peak, 2)
  assert_true(report.is_satisfied())
  let values = report.succeeded().iter().map(pair => pair.1).collect()
  assert_eq(values, [0, 10, 20, 30, 40, 50])
}

///|
/// Under FirstSuccessful, the first winning branch cancels slow branches and
/// waits for their cleanup before returning.
pub async fn coordination_first_successful_cancels_slow() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("slow-a", 1),
      make_branch("fast-b", 2),
      make_branch("slow-c", 3),
    ],
  )
  let started = @runtime.Cond()
  let mut slow_started = 0
  let mut cancelled = 0
  let report = @coordination.scatter_gather(branches, policy=FirstSuccessful, invoke=async fn(
    _,
    value,
    _,
  ) -> Result[Int32, String] noraise {
    if value == 2 {
      while slow_started < 2 {
        started.wait()
      }
      Ok(200)
    } else {
      slow_started += 1
      started.broadcast()
      let block = @runtime.Cond()
      let finished = Ref(false)
      defer (if !finished.val { cancelled += 1 })
      block.wait()
      finished.val = true
      Ok(value)
    }
  })
  assert_true(report.is_satisfied())
  assert_eq(cancelled, 2)
  guard report.first_success() is Some((winner, value)) else {
    fail("expected winning branch")
  }
  assert_eq(winner.to_string(), "fast-b")
  assert_eq(value, 200)
}

///|
/// Under Quorum(3) over four branches, two failures immediately cancel the
/// remaining two active branches and report failure.
pub async fn coordination_quorum_unreachable_fails_early() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("fail-1", 1),
      make_branch("fail-2", 2),
      make_branch("slow-3", 3),
      make_branch("slow-4", 4),
    ],
  )
  let quorum = @coordination.QuorumCount::from_int(3)
  let started = @runtime.Cond()
  let mut slow_started = 0
  let mut cancelled = 0
  let report = @coordination.scatter_gather(branches, policy=Quorum(quorum), invoke=async fn(
    _,
    value,
    _,
  ) -> Result[Int32, String] noraise {
    if value <= 2 {
      while slow_started < 2 {
        started.wait()
      }
      Err("failed-\{value}")
    } else {
      slow_started += 1
      started.broadcast()
      let block = @runtime.Cond()
      let finished = Ref(false)
      defer (if !finished.val { cancelled += 1 })
      block.wait()
      finished.val = true
      Ok(value)
    }
  })
  assert_eq(report.status(), Failed)
  assert_eq(cancelled, 2)
}

///|
/// Under BestEffort with a real deadline, finished branches keep their values
/// and unfinished branches are cancelled and marked Expired.
pub async fn coordination_best_effort_deadline() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("fast-1", 1),
      make_branch("slow-2", 2),
      make_branch("fast-3", 3),
      make_branch("slow-4", 4),
    ],
  )
  let deadline = @workers.Deadline::after(@lander_core.TimeLimit::millis(30))
  let mut cancelled = 0
  let report = @coordination.scatter_gather(
    branches,
    policy=BestEffort,
    deadline~,
    invoke=async fn(_, value, _) -> Result[Int32, String] noraise {
      if value == 1 || value == 3 {
        Ok(value * 10)
      } else {
        let block = @runtime.Cond()
        let finished = Ref(false)
        defer (if !finished.val { cancelled += 1 })
        block.wait()
        finished.val = true
        Ok(value * 10)
      }
    },
  )
  assert_true(report.is_satisfied())
  assert_eq(cancelled, 2)
  let ok_values = report.succeeded().iter().map(pair => pair.1).collect()
  assert_eq(ok_values, [10, 30])
  assert_true(report.entries()[1].outcome is Expired)
  assert_true(report.entries()[3].outcome is Expired)
}

///|
/// External cancellation of an in-flight scatter-gather cancels every active
/// branch and completes cleanup without leaking tasks.
pub async fn coordination_external_cancel_cleans_up() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("w1", 1),
      make_branch("w2", 2),
    ],
  )
  let started = @runtime.Cond()
  let mut running = 0
  let mut cleaned = 0
  @runtime.with_task_group(group => {
    let task = group.spawn(() => {
      ignore(
        @coordination.scatter_gather(branches, policy=All, invoke=async fn(
          _,
          value,
          _,
        ) -> Result[Int32, String] noraise {
          running += 1
          started.broadcast()
          let block = @runtime.Cond()
          let done = Ref(false)
          defer (if !done.val { cleaned += 1 })
          block.wait()
          done.val = true
          Ok(value)
        }),
      )
    })
    while running < 2 {
      started.wait()
    }
    task.cancel()
    ignore(task.wait()) catch {
      _ => ()
    }
  })
  assert_eq(cleaned, 2)
}

///|
/// map_reduce composes directly with a FirstAvailable ManagedPool and folds
/// partition results in original partition order regardless of completion order.
pub async fn coordination_map_reduce_with_managed_pool() -> Unit {
  let gate = @runtime.Cond()
  let mut release_low = false
  @runtime.with_task_group(group => {
    let pool : @workers.ManagedPool[Int32, Int32] = @workers.ManagedPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      driver=_ => {
        let exited = Ref(false)
        let closed = @runtime.Cond()
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, value) => {
              if value < 2 {
                while !release_low && !exited.val {
                  gate.wait()
                }
              } else {
                release_low = true
                gate.broadcast()
              }
              Ok(value + 100)
            },
            close=() => {
              exited.val = true
              closed.broadcast()
              gate.broadcast()
            },
            kill=() => {
              exited.val = true
              closed.broadcast()
              gate.broadcast()
            },
            wait_exit=() => {
              while !exited.val {
                closed.wait()
              }
              0
            },
          ),
        )
      },
      sizing=Fixed(@workers.PoolSize(4)),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=8, waiters=4),
    )
    let result = @coordination.map_reduce(
      ReadOnlyArray::from_array([0, 1, 2, 3]),
      policy=All,
      limit=@coordination.FanOutLimit::from_int(4),
      map=async fn(_, item, limit_at) -> Result[Int32, String] noraise {
        match limit_at {
          Some(d) =>
            Ok(pool.call(Interactive, item, deadline=d)) catch {
              _ => Err("pool-error")
            }
          None =>
            Ok(pool.call(Interactive, item)) catch {
              _ => Err("pool-error")
            }
        }
      },
      reduce=items => {
        let out : Array[Int32] = []
        for pair in items {
          out.push(pair.1)
        }
        out
      },
    )
    assert_true(result.is_satisfied())
    assert_eq(result.reduced(), [100, 101, 102, 103])
    pool.shutdown()
  })
}

///|
/// Branches never invoke at or after deadline expiry, both when the deadline
/// is already expired before launch and when earlier branches consume it.
pub async fn coordination_never_starts_expired_branches() -> Unit {
  let branches : ReadOnlyArray[@coordination.Branch[Int32]] = ReadOnlyArray::from_array([
      make_branch("first", 1),
      make_branch("second", 2),
    ],
  )
  // 1. Already-expired deadline starts zero branches.
  let stale = @workers.Deadline::after(@lander_core.TimeLimit::millis(5))
  @runtime.sleep(10)
  let calls_stale = Ref(0)
  let r1 : @coordination.GatherReport[Int32, String] = @coordination.scatter_gather(
    branches,
    policy=All,
    deadline=stale,
    invoke=(_, value, _) => {
      calls_stale.val += 1
      Ok(value)
    },
  )
  assert_eq(r1.status(), Expired)
  assert_eq(calls_stale.val, 0)
  assert_true(r1.entries()[0].outcome is Expired)
  assert_true(r1.entries()[1].outcome is Expired)

  // 2. With limit=1, when the first branch outlives the deadline, the second
  //    branch never starts and is recorded as Expired.
  let fresh = @workers.Deadline::after(@lander_core.TimeLimit::millis(15))
  let started_second = Ref(false)
  let r2 = @coordination.scatter_gather(
    branches,
    policy=BestEffort,
    limit=@coordination.FanOutLimit::from_int(1),
    deadline=fresh,
    invoke=async fn(id, value, _) -> Result[Int32, String] noraise {
      if id.to_string() == "second" {
        started_second.val = true
      } else {
        @runtime.sleep(30)
      }
      Ok(value)
    },
  )
  assert_true(r2.is_satisfied())
  assert_false(started_second.val)
  assert_true(r2.entries()[1].outcome is Expired)
}
