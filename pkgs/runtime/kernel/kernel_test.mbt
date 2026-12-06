// Sync tests of the kernel. They run on wasm, wasm-gc, js and native, with no
// event loop (spec scheduler-kernel, "The kernel runs on each target without
// an event loop").

///|
fn at(millis : Int64) -> @kernel.Instant {
  @kernel.Instant::from_millis(millis)
}

///|
fn budget(count : Int32) -> @kernel.StepBudget raise {
  @kernel.StepBudget::from_int(count)
}

///|
test "tasks start in ready order" {
  let s = @kernel.Scheduler::new()
  let log = []
  for name in ["A", "B", "C"] {
    s.spawn(() => log.push(name))
  }
  ignore(s.run_virtual())
  assert_eq(log, ["A", "B", "C"])
  assert_eq(s.live(), 0)
}

///|
test "a task that yields continues after each ready task" {
  let s = @kernel.Scheduler::new()
  let log = []
  for name in ["a", "b"] {
    s.spawn(() => {
      for i in 0..<3 {
        log.push("\{name}\{i}")
        s.pause()
      }
    })
  }
  ignore(s.run_virtual())
  assert_eq(log, ["a0", "b0", "a1", "b1", "a2", "b2"])
}

///|
test "timers wake in due order under a virtual clock" {
  let s = @kernel.Scheduler::new()
  let log = []
  s.spawn(() => {
    s.sleep(30L)
    log.push("slow")
  })
  s.spawn(() => {
    s.sleep(10L)
    log.push("fast")
    s.sleep(40L)
    log.push("fast again")
  })
  let end = s.run_virtual()
  assert_eq(log, ["fast", "slow", "fast again"])
  assert_eq(end.to_millis(), 50L)
}

///|
test "timers wake in due order inside one step" {
  let s = @kernel.Scheduler::new()
  let log = []
  s.spawn(() => {
    s.sleep(30L)
    log.push("A")
  })
  s.spawn(() => {
    s.sleep(10L)
    log.push("B")
  })
  // Start both tasks, then supply time 30: B (due 10) continues before A.
  assert_true(s.step(at(0), budget(100)) is WaitUntil(due) && due == at(10))
  assert_true(s.step(at(30), budget(100)) is Idle(waiting=0))
  assert_eq(log, ["B", "A"])
}

///|
test "timers with the same due time wake in start order" {
  let s = @kernel.Scheduler::new()
  let log = []
  for name in ["A", "B"] {
    s.spawn(() => {
      s.sleep(10L)
      log.push(name)
    })
  }
  assert_true(s.step(at(0), budget(100)) is WaitUntil(due) && due == at(10))
  assert_true(s.step(at(10), budget(100)) is Idle(waiting=0))
  assert_eq(log, ["A", "B"])
}

///|
test "a timer that is not due does not continue" {
  let s = @kernel.Scheduler::new()
  let log = []
  s.spawn(() => {
    s.sleep(10L)
    log.push("done")
  })
  assert_true(s.step(at(0), budget(100)) is WaitUntil(due) && due == at(10))
  assert_true(s.step(at(9), budget(100)) is WaitUntil(due) && due == at(10))
  assert_eq(log, [])
  assert_true(s.step(at(10), budget(100)) is Idle(waiting=0))
  assert_eq(log, ["done"])
}

///|
test "a supplied time before the last one does not move the kernel back" {
  let s = @kernel.Scheduler::new()
  let log = []
  let stored : Ref[((Unit) -> Unit)?] = Ref(None)
  s.spawn(() => {
    s.suspend(wake => stored.val = Some(wake))
    s.sleep(10L)
    log.push("done")
  })
  ignore(s.step(at(0), budget(100)))
  ignore(s.step(at(20), budget(100)))
  ignore(s.step(at(5), budget(100)))
  assert_eq(s.now(), at(20))
  // The task now starts its 10 ms wait: it is due at 30, not at 15.
  guard stored.val is Some(wake) else { fail("no wake-up was stored") }
  wake(())
  assert_true(s.step(at(5), budget(100)) is WaitUntil(due) && due == at(30))
  assert_true(s.step(at(29), budget(100)) is WaitUntil(due) && due == at(30))
  assert_eq(log, [])
  assert_true(s.step(at(30), budget(100)) is Idle(waiting=0))
  assert_eq(log, ["done"])
}

///|
test "a run step reports the next action" {
  // A timer is next.
  let s = @kernel.Scheduler::new()
  s.spawn(() => s.sleep(10L))
  assert_true(s.step(at(0), budget(100)) is WaitUntil(due) && due == at(10))
  // All tasks ended.
  assert_true(s.step(at(10), budget(100)) is Idle(waiting=0))
  // A task waits for a wake-up that no code gave.
  let t = @kernel.Scheduler::new()
  t.spawn(() => t.suspend((_ : (Unit) -> Unit) => ()))
  assert_true(t.step(at(0), budget(100)) is Idle(waiting=1))
}

///|
test "the budget ends a step" {
  let s = @kernel.Scheduler::new()
  let continued = Ref(0)
  for _ in 0..<2 {
    s.spawn(() => {
      while true {
        continued.val += 1
        s.pause()
      }
    })
  }
  assert_true(s.step(at(0), budget(100)) is Ready)
  assert_eq(continued.val, 100)
}

///|
test "budget limits" {
  for input in [0, -1] {
    let outcome = try {
      ignore(@kernel.StepBudget::from_int(input))
      None
    } catch {
      @kernel.InvalidStepBudget(input~, rule~) => Some((input, rule))
    }
    assert_eq(outcome, Some((input, @kernel.StepBudgetRule::Positive)))
  }
  assert_eq(budget(1).to_int(), 1)
  assert_eq(budget(2147483647).to_int(), 2147483647)
  assert_eq(@kernel.StepBudget::largest().to_int(), 2147483647)
}

///|
test "a wake-up between two steps carries its value" {
  let s = @kernel.Scheduler::new()
  let log = []
  let stored : Ref[((Int32) -> Unit)?] = Ref(None)
  s.spawn(() => {
    let value = s.suspend(wake => stored.val = Some(wake))
    log.push(value)
  })
  assert_true(s.step(at(0), budget(100)) is Idle(waiting=1))
  guard stored.val is Some(wake) else { fail("no wake-up was stored") }
  // The wake-up does not run the task during the call.
  wake(7)
  assert_eq(log, [])
  assert_true(s.step(at(0), budget(100)) is Idle(waiting=0))
  assert_eq(log, [7])
}

///|
test "a second wake-up of the same wait has no effect" {
  let s = @kernel.Scheduler::new()
  let log = []
  let stored : Ref[((Int32) -> Unit)?] = Ref(None)
  s.spawn(() => {
    let value = s.suspend(wake => stored.val = Some(wake))
    log.push(value)
  })
  ignore(s.step(at(0), budget(100)))
  guard stored.val is Some(wake) else { fail("no wake-up was stored") }
  wake(7)
  wake(8)
  ignore(s.step(at(0), budget(100)))
  assert_true(s.step(at(0), budget(100)) is Idle(waiting=0))
  assert_eq(log, [7])
}

///|
test "a run with a virtual clock is deterministic" {
  fn run() -> (Array[String], @kernel.Instant) {
    let s = @kernel.Scheduler::new()
    let log = []
    s.spawn(() => {
      s.sleep(30L)
      log.push("slow")
    })
    s.spawn(() => {
      s.sleep(10L)
      log.push("fast")
    })
    s.spawn(() => {
      s.pause()
      log.push("ready")
    })
    (log, s.run_virtual())
  }
  let (first_log, first_end) = run()
  let (second_log, second_end) = run()
  assert_eq(first_log, ["ready", "fast", "slow"])
  assert_eq(first_log, second_log)
  assert_eq(first_end, second_end)
}

///|
test "a long wait takes no real time" {
  let s = @kernel.Scheduler::new()
  s.spawn(() => s.sleep(3_600_000L))
  let end = s.run_virtual()
  assert_eq(end.to_millis(), 3_600_000L)
}

///|
test "a cancelled timer does not wake" {
  let s = @kernel.Scheduler::new()
  let log : Array[String] = []
  let timer = s.wake_after(10L, () => log.push("woke"))
  timer.cancel()
  guard s.step(at(0), budget(100)) is Idle(waiting=0) else {
    fail("expected idle")
  }
  assert_eq(log, [])
}

///|
test "a cancelled timer leaves the report to the next timer" {
  let s = @kernel.Scheduler::new()
  let log : Array[String] = []
  let first = s.wake_after(10L, () => log.push("first"))
  ignore(s.wake_after(20L, () => log.push("second")))
  first.cancel()
  guard s.step(at(0), budget(100)) is WaitUntil(due) else {
    fail("expected a wait")
  }
  assert_eq(due.to_millis(), 20L)
  guard s.step(due, budget(100)) is Idle(waiting=0) else {
    fail("expected idle")
  }
  assert_eq(log, ["second"])
}
