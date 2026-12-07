// The conformance scenarios of the async runtime. Each one uses only the
// contract and returns its record of events. The core engine is the
// reference: a scenario must pass on wasm, js and native before the kernel
// engine is changed to match (spec async-runtime, "The two engines give the
// same results"). Each scenario has one expected record; the two harnesses
// compare against the same value (design add-runtime-scheduler, TST-1).

///|
/// The test failure of the scenarios that raise one.
priv suberror Boom

///|
/// Scenario "Tasks overlap": task A yields between `a1` and `a2`, and task B
/// sleeps between `b1` and `b2`.
pub async fn tasks_overlap() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(() => {
      log.push("a1")
      @runtime.pause()
      log.push("a2")
    })
    group.spawn_bg(() => {
      log.push("b1")
      @runtime.sleep(5)
      log.push("b2")
    })
  })
  log
}

///|
pub fn tasks_overlap_expected() -> Array[String] {
  ["a1", "b1", "a2", "b2"]
}

///|
/// Scenario "A task fails": the failure cancels the waiting task A, the
/// group waits for it, and `with_task_group` raises the failure.
pub async fn group_end_failure() -> Array[String] {
  let log = []
  let outcome = try {
    @runtime.with_task_group(group => {
      group.spawn_bg(() => {
        defer log.push("A ended")
        @runtime.sleep(1000)
        log.push("A not cancelled")
      })
      group.spawn_bg(() => raise Boom)
    })
    "no error"
  } catch {
    Boom => "Boom"
    _ => "other"
  }
  log.push(outcome)
  log
}

///|
pub fn group_end_failure_expected() -> Array[String] {
  ["A ended", "Boom"]
}

///|
/// Scenario "A no-wait task": the group cancels the no-wait task when the
/// other work ends, and still waits for its end.
pub async fn no_wait_task() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      defer log.push("ended")
      @runtime.sleep(100000)
    })
    @runtime.pause()
  })
  log
}

///|
pub fn no_wait_task_expected() -> Array[String] {
  ["ended"]
}

///|
/// Scenario "An allowed failure": the group does not raise the failure of a
/// task with the allow-failure option.
pub async fn allowed_failure() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(allow_failure=true, () => raise Boom)
    group.spawn_bg(() => {
      @runtime.sleep(5)
      log.push("other")
    })
  })
  log
}

///|
pub fn allowed_failure_expected() -> Array[String] {
  ["other"]
}

///|
/// Scenario "Group cleanup" with "A protected step": a protected step in the
/// unwind of a cancelled task runs to its end, and the cleanup steps run
/// after the last task, the second one first.
pub async fn group_cleanup() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.add_defer(() => log.push("cleanup 1"))
    group.add_defer(() => log.push("cleanup 2"))
    let task = group.spawn(allow_failure=true, () => {
      defer @runtime.protect_from_cancel(() => {
        @runtime.sleep(10)
        log.push("protected")
      })
      @runtime.sleep(1000)
    })
    @runtime.pause()
    task.cancel()
  })
  log
}

///|
pub fn group_cleanup_expected() -> Array[String] {
  ["protected", "cleanup 2", "cleanup 1"]
}

///|
/// Scenario "Code that does not wait": a cancellation before the first run
/// does not stop a task that never waits. The task runs to its end, its
/// cancellation check is true, and a wait for its result gives its value.
pub async fn cancel_before_first_run() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    let task = group.spawn(
      () => {
        for i in 0..<10 {
          log.push("v\{i}")
        }
        log.push(
          if @runtime.is_being_cancelled() {
            "check true"
          } else {
            "check false"
          },
        )
      },
      allow_failure=true,
    )
    task.cancel()
    let code = try {
      task.wait()
      "value"
    } catch {
      @runtime.WaitedTaskAlreadyCancelled => "wait cancelled"
      _ => "wait other"
    }
    log.push(code)
  })
  log
}

///|
pub fn cancel_before_first_run_expected() -> Array[String] {
  [
    "v0", "v1", "v2", "v3", "v4", "v5", "v6", "v7", "v8", "v9", "check true", "value",
  ]
}

///|
/// Scenario "The result of a task that a cancellation ended": the wait
/// raises `WaitedTaskAlreadyCancelled`.
pub async fn cancelled_task_result() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    let task = group.spawn(allow_failure=true, () => {
      @runtime.sleep(1000)
      1
    })
    @runtime.pause()
    task.cancel()
    let code = try {
      ignore(task.wait())
      "value"
    } catch {
      @runtime.WaitedTaskAlreadyCancelled => "cancelled task"
      _ => "other"
    }
    log.push(code)
  })
  log
}

///|
pub fn cancelled_task_result_expected() -> Array[String] {
  ["cancelled task"]
}

///|
/// Scenario "A queue gives a value to a waiting task".
pub async fn queue_delivery() -> Array[String] {
  let log = []
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  @runtime.with_task_group(group => {
    group.spawn_bg(() => log.push("got \{queue.get()}"))
    @runtime.pause()
    queue.put(7)
  })
  log
}

///|
pub fn queue_delivery_expected() -> Array[String] {
  ["got 7"]
}

///|
/// Scenario "A cancelled waiter": the cancelled task A leaves the queue, so
/// the value goes to task B.
pub async fn queue_cancelled_waiter() -> Array[String] {
  let log = []
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  @runtime.with_task_group(group => {
    let a = group.spawn(() => log.push("A\{queue.get()}"), allow_failure=true)
    group.spawn_bg(() => log.push("B\{queue.get()}"))
    @runtime.pause()
    a.cancel()
    @runtime.pause()
    ignore(queue.try_put(7))
  })
  log
}

///|
pub fn queue_cancelled_waiter_expected() -> Array[String] {
  ["B7"]
}

///|
/// Scenario "A closed queue": a waiting getter gets `QueueAlreadyClosed`.
pub async fn queue_closed() -> Array[String] {
  let log = []
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  @runtime.with_task_group(group => {
    group.spawn_bg(() => {
      ignore(queue.get()) catch {
        @runtime.QueueAlreadyClosed => log.push("closed")
        _ => log.push("other")
      }
    })
    @runtime.pause()
    queue.close()
  })
  log
}

///|
pub fn queue_closed_expected() -> Array[String] {
  ["closed"]
}

///|
/// Whether `elapsed` ms satisfies a cancellation limit of `limit` ms on a
/// `sleep` ms wait under `self`. Virtual time is exact; a real host clock may
/// fire up to `rounding()` ms early or later under OS scheduling jitter while
/// still cancelling before `sleep`.
fn Clock::timed_out_in_window(
  self : Clock,
  elapsed : Int64,
  limit : Int64,
  sleep : Int64,
) -> Bool {
  match self {
    Virtual => elapsed == limit
    RealHost => elapsed >= limit - self.rounding() && elapsed < sleep
  }
}

///|
/// Scenario "Time limits follow the clock of the engine": a slow step ends
/// at the limit with the given error, the optional form gives `None`, and a
/// step in time gives its value.
pub async fn time_limits(clock~ : Clock) -> Array[String] {
  let log = []
  let start = @runtime.now()
  let outcome = try {
    @runtime.with_timeout(50, error=Boom, () => {
      defer {
        let elapsed = @runtime.now() - start
        log.push(
          if clock.timed_out_in_window(elapsed, 50L, 1000L) {
            "step ended at limit"
          } else {
            "step ended at \{elapsed}"
          },
        )
      }
      @runtime.sleep(1000)
    })
    "no error"
  } catch {
    Boom => "Boom"
    _ => "other"
  }
  log.push(outcome)
  let none : Int32? = @runtime.with_timeout_opt(50, () => {
    @runtime.sleep(1000)
    1
  })
  log.push(if none is None { "None" } else { "Some" })
  log.push(
    @runtime.with_timeout(1000, () => {
      @runtime.sleep(10)
      "in time"
    }),
  )
  log
}

///|
pub fn time_limits_expected() -> Array[String] {
  ["step ended at limit", "Boom", "None", "in time"]
}

///|
/// The clock that a harness runs a scenario on.
pub(all) enum Clock {
  /// The virtual clock of a driver. A sleep never ends early on it.
  Virtual
  /// A real host clock in whole milliseconds. A timer can end up to 1 ms
  /// early on it.
  RealHost
}

///|
/// The milliseconds that a sleep can end early on the clock.
fn Clock::rounding(self : Clock) -> Int64 {
  match self {
    Virtual => 0L
    RealHost => 1L
  }
}

///|
/// Scenario "The clock moves with a sleep": after a sleep of 20
/// milliseconds, the clock shows at least 20 milliseconds more, less the
/// rounding of the clock.
pub async fn clock_sleep(clock~ : Clock) -> Array[String] {
  let start = @runtime.now()
  @runtime.sleep(20)
  let elapsed = @runtime.now() - start
  [if elapsed >= 20L - clock.rounding() { "moved" } else { "did not move" }]
}

///|
pub fn clock_sleep_expected() -> Array[String] {
  ["moved"]
}

///|
/// Scenario "Waiters in order": tasks A, B and C wait for a mutex in that
/// order and get it in that order.
pub async fn mutex_order() -> Array[String] {
  let log = []
  let mutex = @runtime.Mutex()
  @runtime.with_task_group(group => {
    mutex.acquire()
    for name in ["A", "B", "C"] {
      group.spawn_bg(() => {
        mutex.acquire()
        log.push(name)
        @runtime.pause()
        mutex.release()
      })
    }
    @runtime.pause()
    mutex.release()
  })
  log
}

///|
pub fn mutex_order_expected() -> Array[String] {
  ["A", "B", "C"]
}

///|
/// Scenario "A semaphore limits the tasks": no more than two of five tasks
/// hold the semaphore at one time.
pub async fn semaphore_limit() -> Array[String] {
  let sem = @runtime.Semaphore(2)
  let mut held = 0
  let mut most = 0
  @runtime.with_task_group(group => {
    for _ in 0..<5 {
      group.spawn_bg(() => {
        sem.acquire()
        held += 1
        if held > most {
          most = held
        }
        @runtime.sleep(10)
        held -= 1
        sem.release()
      })
    }
  })
  ["most \{most}"]
}

///|
pub fn semaphore_limit_expected() -> Array[String] {
  ["most 2"]
}

///|
/// Scenario "A condition wakes all waiters": a broadcast wakes the three
/// waiting tasks.
pub async fn cond_broadcast() -> Array[String] {
  let cond = @runtime.Cond()
  let mut woke = 0
  @runtime.with_task_group(group => {
    for _ in 0..<3 {
      group.spawn_bg(() => {
        cond.wait()
        woke += 1
      })
    }
    @runtime.pause()
    cond.broadcast()
  })
  ["woke \{woke}"]
}

///|
pub fn cond_broadcast_expected() -> Array[String] {
  ["woke 3"]
}

///|
/// Scenario "A cancelled caller joins its timed step": an owner cancels a
/// task that waits in `with_timeout`. The timed step runs its protected
/// cleanup, and the enclosing group ends only after that cleanup.
pub async fn timeout_caller_cancelled() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.add_defer(() => log.push("group cleanup"))
    let caller = group.spawn(allow_failure=true, () => {
      @runtime.with_timeout(1000, () => {
        defer @runtime.protect_from_cancel(() => {
          @runtime.sleep(10)
          log.push("step cleanup")
        })
        @runtime.sleep(500)
      })
    })
    @runtime.pause()
    caller.cancel()
  })
  log
}

///|
pub fn timeout_caller_cancelled_expected() -> Array[String] {
  ["step cleanup", "group cleanup"]
}

///|
/// Scenario "A protected step ends after its limit": the limit cancels the
/// step, the step ends with a value in a protected part, and the optional
/// form gives that value, as in core.
pub async fn timeout_protected_value() -> Array[String] {
  let value : Int32? = @runtime.with_timeout_opt(5, () => {
    @runtime.protect_from_cancel(() => @runtime.sleep(20))
    7
  })
  [if value is Some(7) { "Some 7" } else { "other" }]
}

///|
pub fn timeout_protected_value_expected() -> Array[String] {
  ["Some 7"]
}

///|
/// Scenario "A zero-capacity queue hands over": the producer puts before the
/// consumer gets, and the value passes from the waiting putter.
pub async fn queue_rendezvous() -> Array[String] {
  let log = []
  let queue : @runtime.Queue[Int32] = @runtime.Queue(kind=Blocking(0))
  @runtime.with_task_group(group => {
    group.spawn_bg(() => {
      queue.put(7)
      log.push("put ended")
    })
    @runtime.pause()
    log.push("got \{queue.get()}")
  })
  log
}

///|
pub fn queue_rendezvous_expected() -> Array[String] {
  ["got 7", "put ended"]
}

///|
/// Scenario "try_put does not discard": on a full queue that discards,
/// `try_put` gives false and keeps the stored item.
pub async fn queue_try_put_full() -> Array[String] {
  let log = []
  let oldest : @runtime.Queue[String] = @runtime.Queue(kind=DiscardOldest(1))
  let latest : @runtime.Queue[String] = @runtime.Queue(kind=DiscardLatest(1))
  for queue in [oldest, latest] {
    ignore(queue.try_put("A"))
    let admitted = queue.try_put("B")
    log.push("\{admitted} \{queue.get()}")
  }
  log
}

///|
pub fn queue_try_put_full_expected() -> Array[String] {
  ["false A", "false A"]
}
