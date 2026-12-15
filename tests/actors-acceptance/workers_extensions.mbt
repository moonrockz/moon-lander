///|
/// Saturated calls to one named service never block or consume permits of
/// another service, and unknown services fail immediately.
pub async fn service_directory_isolates_saturated_service() -> Unit {
  let analysis = @workers.ServiceName::parse("analysis")
  let indexing = @workers.ServiceName::parse("indexing")
  let missing = @workers.ServiceName::parse("missing")
  let hold = @runtime.Cond()
  let mut release = false
  let mut analysis_active = false
  @runtime.with_task_group(group => {
    let make_pool = (block_calls : Bool) => {
      @workers.ManagedPool::start(
        launch=task => group.spawn_bg(task, no_wait=true),
        driver=_ => {
          let exited = Ref(false)
          let closed = @runtime.Cond()
          Ok(
            @workers.Session(
              initialize=() => Ok(()),
              invoke=(_, value : Int32) => {
                if block_calls {
                  analysis_active = true
                  hold.broadcast()
                  while !release && !exited.val {
                    hold.wait()
                  }
                }
                Ok(value * 2)
              },
              close=() => {
                exited.val = true
                closed.broadcast()
                hold.broadcast()
              },
              kill=() => {
                exited.val = true
                closed.broadcast()
                hold.broadcast()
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
        sizing=Fixed(@workers.PoolSize(1)),
        dispatch=FirstAvailable,
        limits=@workers.QueueLimits(pending=1, waiters=1),
      )
    }
    let analysis_pool = make_pool(true)
    let indexing_pool = make_pool(false)
    // Duplicate names are rejected before dispatch.
    let dup : Result[
      @workers.ServiceDirectory[Int32, Int32],
      @workers.ServiceError,
    ] = Ok(
      @workers.ServiceDirectory::new(
        ReadOnlyArray::from_array([
          (analysis, analysis_pool),
          (analysis, indexing_pool),
        ]),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(dup is Err(DuplicateService(name)) && name == analysis)

    let directory = @workers.ServiceDirectory::new(
      ReadOnlyArray::from_array([
        (analysis, analysis_pool),
        (indexing, indexing_pool),
      ]),
    )
    assert_eq(directory.services(), [analysis, indexing])

    // Saturate `analysis` with one active call and one queued call.
    let first = group.spawn(() => directory.call(analysis, Batch, 10))
    while !analysis_active {
      hold.wait()
    }
    let second = group.spawn(() => directory.call(analysis, Batch, 20))
    while analysis_pool.metrics().pending < 1 {
      @runtime.pause()
    }
    let third : Result[Int32, @workers.ServiceCallError] = Ok(
      directory.call(analysis, Batch, 30, admission=Reject),
    ) catch {
      err => Err(err)
    }
    assert_true(third is Err(Pool(Overloaded)))

    // `indexing` continues serving immediately despite `analysis` saturation.
    let idx_reply = directory.call(indexing, Interactive, 21)
    assert_eq(idx_reply, 42)

    // Unknown service fails immediately without touching any pool.
    let unknown : Result[Int32, @workers.ServiceCallError] = Ok(
      directory.call(missing, Interactive, 1),
    ) catch {
      err => Err(err)
    }
    assert_true(unknown is Err(UnknownService(name)) && name == missing)

    release = true
    hold.broadcast()
    assert_eq(first.wait(), 20)
    assert_eq(second.wait(), 40)
    directory.shutdown()
  })
}

///|
/// ProgressivePool delivers ordered partial updates before the final reply and
/// drops late partial updates emitted after timeout or cancellation.
pub async fn progressive_pool_ordered_partials_and_late_drop() -> Unit {
  let late_emit : Ref[((String) -> Unit)?] = Ref(None)
  let timed_out_started = @runtime.Cond()
  let mut slow_running = false
  @runtime.with_task_group(group => {
    let pool : @workers.ProgressivePool[String, String, String] = @workers.ProgressivePool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      driver=_ => {
        let exited = Ref(false)
        let closed = @runtime.Cond()
        Ok(
          @workers.ProgressiveSession(
            initialize=() => Ok(()),
            invoke=(_, req, emit) => {
              if req == "normal" {
                emit("step-1")
                emit("step-2")
                Ok("done")
              } else {
                emit("started")
                late_emit.val = Some(emit)
                slow_running = true
                timed_out_started.broadcast()
                while !exited.val {
                  closed.wait()
                }
                // Simulate a retiring session emitting one buffered late update.
                emit("late-after-exit")
                Err("killed")
              }
            },
            close=() => {
              exited.val = true
              closed.broadcast()
            },
            kill=() => {
              exited.val = true
              closed.broadcast()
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
      sizing=Fixed(@workers.PoolSize(1)),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=4, waiters=2),
      spec=@workers.WorkerSpec(
        call_timeout=@lander_core.TimeLimit::millis(30),
        stop_grace=@lander_core.TimeLimit::millis(10),
      ),
    )

    // 1. Ordered partial delivery before final reply.
    let seen : Array[String] = []
    let reply = pool.call(Interactive, "normal", on_partial=p => seen.push(p))
    assert_eq(reply, "done")
    assert_eq(seen, ["step-1", "step-2"])

    // 2. Late partial updates after timeout are dropped.
    let timeout_seen : Array[String] = []
    let timed : Result[String, @workers.WorkerPoolError] = Ok(
      pool.call(Interactive, "slow", on_partial=p => timeout_seen.push(p)),
    ) catch {
      err => Err(err)
    }
    assert_true(timed is Err(TimedOut(_)))
    assert_eq(timeout_seen, ["started"])
    if late_emit.val is Some(stale) {
      stale("late-manual-buffer")
    }
    assert_eq(timeout_seen, ["started"])
    ignore(slow_running)
    pool.shutdown()
  })
}

///|
/// Default ManagedPool::call never replays failed work, while opt-in
/// RetryPolicy::Idempotent retries retryable errors within budget and deadline
/// and stops immediately on non-retryable failures.
pub async fn retry_policy_no_replay_default_and_idempotent_opt_in() -> Unit {
  let attempts = Ref(0)
  @runtime.with_task_group(group => {
    let pool : @workers.ManagedPool[String, String] = @workers.ManagedPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      driver=_ => {
        let exited = Ref(false)
        let closed = @runtime.Cond()
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, req) => {
              attempts.val += 1
              if req == "always-fail" {
                Err("transient")
              } else if req == "flaky-once" {
                if attempts.val == 1 {
                  Err("transient")
                } else {
                  Ok("recovered")
                }
              } else if req == "fatal" {
                Err("fatal")
              } else {
                Ok("ok")
              }
            },
            close=() => {
              exited.val = true
              closed.broadcast()
            },
            kill=() => {
              exited.val = true
              closed.broadcast()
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
      sizing=Fixed(@workers.PoolSize(1)),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=4, waiters=2),
      spec=@workers.WorkerSpec(
        restart_budget=@workers.RestartBudget(
          max_restarts=@workers.RestartCount(10),
          window=@lander_core.TimeLimit::seconds(60),
          backoff=[@lander_core.TimeLimit::millis(1)],
        ),
      ),
    )

    // 1. Default policy never replays.
    attempts.val = 0
    let default_res : Result[String, @workers.WorkerPoolError] = Ok(
      pool.call(Interactive, "always-fail"),
    ) catch {
      err => Err(err)
    }
    assert_true(default_res is Err(WorkerFailed("transient")))
    assert_eq(attempts.val, 1)

    // 2. Opt-in Idempotent retries transient failure and succeeds on attempt 2.
    attempts.val = 0
    let budget = @workers.RetryBudget(max_retries=2, backoff=[
      @lander_core.TimeLimit::millis(5),
    ])
    let recovered = pool.call(
      Interactive,
      "flaky-once",
      retry=Idempotent(budget, err => err is WorkerFailed("transient")),
    )
    assert_eq(recovered, "recovered")
    assert_eq(attempts.val, 2)

    // 3. Non-retryable failure stops immediately without spending retry budget.
    attempts.val = 0
    let non_retryable : Result[String, @workers.WorkerPoolError] = Ok(
      pool.call(
        Interactive,
        "fatal",
        retry=Idempotent(budget, err => err is WorkerFailed("transient")),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(non_retryable is Err(WorkerFailed("fatal")))
    assert_eq(attempts.val, 1)

    // 4. Retry stops with Expired(Queued) when backoff would exceed deadline.
    attempts.val = 0
    let long_backoff = @workers.RetryBudget(max_retries=2, backoff=[
      @lander_core.TimeLimit::seconds(5),
    ])
    // Give the first dispatch room to run on a busy host. No timer needs
    // to fire. The five-second delay must exceed even the full budget.
    let deadline = @workers.Deadline::after(@lander_core.TimeLimit::seconds(2))
    let considered = Ref(false)
    let expired : Result[String, @workers.WorkerPoolError] = Ok(
      pool.call(
        Interactive,
        "always-fail",
        deadline~,
        retry=Idempotent(long_backoff, err => {
          considered.val = err is WorkerFailed("transient") &&
            !deadline.expired()
          err is WorkerFailed(_)
        }),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(considered.val)
    assert_true(expired is Err(Expired(Queued)))
    assert_eq(attempts.val, 1)

    pool.shutdown()
  })
}

///|
/// Default WorkerSpec sends zero heartbeat probes, while an opt-in
/// HeartbeatSpec kills an unresponsive session after max_missed probes and
/// starts a healthy replacement on subsequent demand.
pub async fn heartbeat_probe_disabled_by_default_and_recovers_unhealthy_remote() -> Unit {
  // 1. Default WorkerSpec never invokes session.probe.
  let default_probes = Ref(0)
  @runtime.with_task_group(group => {
    let pool : @workers.ManagedPool[Int32, Int32] = @workers.ManagedPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      driver=_ => {
        let exited = Ref(false)
        let closed = @runtime.Cond()
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, value) => Ok(value + 1),
            close=() => {
              exited.val = true
              closed.broadcast()
            },
            kill=() => {
              exited.val = true
              closed.broadcast()
            },
            wait_exit=() => {
              while !exited.val {
                closed.wait()
              }
              0
            },
            probe=() => {
              default_probes.val += 1
              Err("should not run")
            },
          ),
        )
      },
      sizing=Fixed(@workers.PoolSize(1)),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=2, waiters=1),
    )
    assert_eq(pool.call(Interactive, 41), 42)
    @runtime.sleep(20)
    assert_eq(default_probes.val, 0)
    pool.shutdown()
  })

  // 2. Opt-in HeartbeatSpec kills unhealthy idle session after 2 missed probes
  //    and starts a fresh session on the next call.
  let sessions_started = Ref(0)
  let killed_sessions = Ref(0)
  let unexpected_exits = Ref(0)
  let observed = @runtime.Cond()
  @runtime.with_task_group(group => {
    let hb = @workers.HeartbeatSpec(
      interval=@lander_core.TimeLimit::millis(10),
      max_missed=2,
    )
    let pool : @workers.ManagedPool[Int32, Int32] = @workers.ManagedPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      driver=_ => {
        sessions_started.val += 1
        let id = sessions_started.val
        let exited = Ref(false)
        let closed = @runtime.Cond()
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, value) => Ok(id * 100 + value),
            close=() => {
              exited.val = true
              closed.broadcast()
            },
            kill=() => {
              killed_sessions.val += 1
              exited.val = true
              closed.broadcast()
            },
            wait_exit=() => {
              while !exited.val {
                closed.wait()
              }
              0
            },
            probe=() => if id == 1 { Err("peer silent") } else { Ok(()) },
          ),
        )
      },
      sizing=Fixed(@workers.PoolSize(1)),
      dispatch=FirstAvailable,
      limits=@workers.QueueLimits(pending=2, waiters=1),
      spec=@workers.WorkerSpec(
        restart_budget=@workers.RestartBudget(
          max_restarts=@workers.RestartCount(4),
          window=@lander_core.TimeLimit::seconds(60),
          backoff=[@lander_core.TimeLimit::millis(5)],
        ),
        heartbeat=hb,
      ),
      observe=event => {
        if event is UnexpectedExit(_, _) {
          unexpected_exits.val += 1
          observed.broadcast()
        }
      },
    )
    // First call runs on session 1.
    assert_eq(pool.call(Interactive, 1), 101)
    // Wait for two consecutive missed heartbeats to kill session 1.
    while unexpected_exits.val < 1 {
      observed.wait()
    }
    assert_eq(killed_sessions.val, 1)
    // Next call starts replacement session 2.
    assert_eq(pool.call(Interactive, 2), 202)
    assert_eq(sessions_started.val, 2)
    pool.shutdown()
  })
}
