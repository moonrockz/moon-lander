# Runtime

Package: `moonrockz/moon-lander-runtime`

The async runtime contract of the Moon-Lander framework: one set of task,
time, cancellation and coordination operations on wasm, wasm-gc, js and
native. The build target selects the engine. On native, js and wasm, the
contract is `moonbitlang/core/async` itself: the package gives the core
functions and types again, with no wrapper. On wasm-gc, the same names run on
a scheduler kernel in MoonBit only.

A library that imports this package as `@runtime` writes one source with no
target condition:

```text
pub async fn demo() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(() => { log.push("a1"); @runtime.pause(); log.push("a2") })
    group.spawn_bg(() => { log.push("b1"); @runtime.sleep(5); log.push("b2") })
  })
  log
}
```

On each target the record is `a1`, `b1`, `a2`, `b2`.

## Packages

| Package | Targets | Content |
| --- | --- | --- |
| `moonrockz/moon-lander-runtime` | wasm, wasm-gc, js, native | The contract |
| `moonrockz/moon-lander-runtime/kernel` | wasm, wasm-gc, js, native | The scheduler kernel |
| `moonrockz/moon-lander-runtime/driver` | wasm-gc | The drivers |

## The contract

| Area | Names |
| --- | --- |
| Task groups | `with_task_group`; `TaskGroup` with `spawn`, `spawn_bg`, the no-wait and allow-failure options, `add_defer` and `return_immediately` |
| Tasks | `Task` with `wait`, `try_wait` and `cancel`; `WaitedTaskAlreadyCancelled` |
| Yield and time | `pause`, `sleep`, `now` |
| Cancellation | `is_being_cancelled`, `protect_from_cancel`, `handle_cancellation` |
| Time limits | `with_timeout`, `with_timeout_opt`, `TimeoutError` |
| Coordination | `Mutex`, `Cond`, `Semaphore`; `Queue` with its `Kind` and `QueueAlreadyClosed` |

The core engine is the reference. When the two engines differ, the behavior
of `moonbitlang/core/async` is the correct one: a conformance scenario in
`tests/runtime-conformance` must pass on the core harness first, and the
kernel engine changes to match. The remaining drivers arrive with the later
task groups of the OpenSpec change `add-runtime-scheduler`. Do not release
the module before the change is complete.

## Engines and drivers

On native, js and wasm, a program starts with `async fn main`, as with
`moonbitlang/core/async`. On wasm-gc, a driver of
`moonrockz/moon-lander-runtime/driver` runs the engine:

- `run_virtual(main)` runs `main` to its end with a virtual clock, from sync
  code. A test uses it: a long wait takes no real time.
- `run_blocking(main)` runs `main` to its end with the real clock of the
  host, from sync code. A program under Moonrun uses it. The host gives a
  wasm-gc program no timer, so when no task is ready the driver reads the
  clock in a loop until the earliest timer is due: it uses a processor core
  during that wait.
- `Pump` serves a host that owns the loop, such as a page: `Pump::start`
  starts the main task, `step` takes the time of the host and reports the
  next action, and `result` gives the value of the main task. An event from
  the host enters through a sync operation of a contract value, such as
  `Queue::try_put`, and the host then calls the step.

When the main task of `run_virtual` or `run_blocking` waits, no task is
ready and no timer exists, the run raises the typed failure `StallError`.
The pump does not: its host can still bring an event.

With no driver on wasm-gc, work that does not wait still ends: an operation
that must wait first runs the ready tasks, and then leaves its caller
suspended. The program does not stop. Do not call `hosting.run_embedded`
inside a driver task: the embedded host runs its command with no driver, so
run it from sync host code only. See
[the runtime guide](../../docs/guides/runtime/index.md) for the drivers in
use.

The kernel is a scheduler value with a ready queue, a timer heap and
wake-ups. It reads no clock: a driver gives each run step the time as an
`Instant` and a `StepBudget`, and gets the next action (`Ready`,
`WaitUntil(due)` or `Idle(waiting~)`). See
[the kernel README](kernel/README.mbt.md) for the step contract and a small
driver loop.
