# Scheduler kernel

The kernel runs cooperative tasks, timers and wake-ups in MoonBit only, on
wasm, wasm-gc, js and native, without an event loop. It reads no clock and
calls no host function: a driver gives each run step the time as an
`Instant` and gets the next action.

A `Scheduler` is an explicit value. `spawn` adds a task. A task yields with
`pause`, waits with `sleep`, or waits for a wake-up with `suspend`, where
code outside the task gives the wake-up. One run step,
`step(now, budget)`, makes the due timers ready, continues ready tasks until
the `StepBudget` is spent or none is ready, and reports `Next`:

| Report | Meaning for the driver |
| --- | --- |
| `Ready` | Tasks are ready: run a step again |
| `WaitUntil(due)` | No task is ready: the earliest timer is due at `due` |
| `Idle(waiting~)` | No task is ready and no timer exists; `waiting` tasks still wait for a wake-up |

The budget is a checked positive count of task continuations
(`StepBudget::from_int`). It keeps a host responsive: tasks that yield in a
loop cannot keep one step busy without end. `run_virtual` is the run for a
test: when no task is ready, it moves its clock to the due time of the
earliest timer, so a long wait takes no real time.

A small driver loop, as a test that runs on each target:

```mbt check
///|
test "a driver loop moves the kernel" {
  let s = @kernel.Scheduler::new()
  let log = []
  s.spawn(() => {
    log.push("start")
    s.sleep(20L)
    log.push("done")
  })
  let budget = @kernel.StepBudget::from_int(100)
  // The driver supplies the time; here it plays the clock of a host.
  guard s.step(@kernel.Instant::from_millis(0), budget) is WaitUntil(due) else {
    fail("expected a wait")
  }
  assert_eq(due.to_millis(), 20L)
  assert_eq(log, ["start"])
  guard s.step(due, budget) is Idle(waiting=0) else { fail("expected idle") }
  assert_eq(log, ["start", "done"])
}
```

The two compiler async intrinsics of the kernel stay in one file,
`intrinsics.mbt`. Outside test files, only this package,
`pkgs/hosting/run.embedded.mbt` and the frozen Moonx runtime may bind one;
`mise run validate` applies that rule.
