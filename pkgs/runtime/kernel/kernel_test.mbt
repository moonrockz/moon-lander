// Sync tests of the kernel. They run on wasm, wasm-gc, js and native, with no
// event loop (spec scheduler-kernel, "The kernel runs on each target without
// an event loop").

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
  assert_eq(end, 50L)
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
  assert_true(s.tick(0L) is WaitUntil(10L))
  assert_true(s.tick(30L) is Idle(waiting=0))
  assert_eq(log, ["B", "A"])
}

///|
test "a driver sees the next due time and steps the scheduler" {
  let s = @kernel.Scheduler::new()
  let log = []
  s.spawn(() => {
    s.sleep(5L)
    log.push("done")
  })
  assert_true(s.tick(0L) is WaitUntil(5L))
  assert_true(s.tick(4L) is WaitUntil(5L))
  assert_eq(log, [])
  assert_true(s.tick(5L) is Idle(waiting=0))
  assert_eq(log, ["done"])
}
