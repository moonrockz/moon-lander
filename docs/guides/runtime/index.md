---
title: Run async code on wasm-gc
summary: The three drivers of the runtime module run the scheduler kernel on wasm-gc, and work that does not wait needs no driver.
order: 1
---
# Run async code on wasm-gc

The module `moonrockz/moon-lander-runtime` gives one async contract on four
targets. On native, js and wasm, the contract is `moonbitlang/core/async`
itself, and a program starts with `async fn main`. On wasm-gc, the same names
run on a scheduler kernel in MoonBit only, and a driver of
`moonrockz/moon-lander-runtime/driver` runs the engine.

| Driver | User | Clock | When no task is ready |
| --- | --- | --- | --- |
| `run_virtual` | A sync test | Virtual, starts at 0 | Moves the clock to the earliest timer |
| `run_blocking` | A program under Moonrun or a command-line tool | The clock of the host | Reads the clock until the earliest timer is due |
| `Pump` | A page or another host that owns the loop | The host gives the time to each step | Returns the next action to the host |

## Virtual time for a test

`run_virtual` runs a main task to its end from sync code. When no task is
ready, the clock moves to the due time of the earliest timer, so a long wait
takes no real time.

```moonbit notest
test "a long wait takes no real time" {
  let value = @driver.run_virtual(() => {
    @runtime.sleep(3_600_000)
    42
  })
  assert_eq(value, 42)
}
```

## A blocking run for a program

`run_blocking` runs a main task to its end with the real clock of the host.
A console program for wasm-gc under Moonrun uses it.

```moonbit notest
  let clock = @driver.run_blocking(() => {
    @runtime.sleep(20)
    @runtime.now()
  }) catch {
    _ => {
      println("❌ the blocking run failed")
      panic()
    }
  }
```

The host gives a wasm-gc program no timer. When no task is ready, the
blocking driver reads the clock in a loop until the earliest timer is due,
and it uses a processor core during that wait. For a host that has its own
timer, such as a page, use the pump.

## A pump for a host that owns the loop

With `Pump`, the host starts the main task, calls the step with its own
time, and reads the result. The step does bounded work, never blocks, and
reports the next action: run again, wait until a time, or idle. A program
exports the calls that its host needs:

```moonbit notest
#export_name("start")
pub fn start() -> Unit {
  pump.val = Some(
    @driver.Pump::start(() => {
      @runtime.sleep(20)
      events.get() + 100
    }),
  )
}

#export_name("step")
pub fn step(millis : Int32) -> Int32 {
  guard pump.val is Some(run) else { return -3 }
  match run.step(millis.to_int64()) {
    Ready => -1
    WaitUntil(due) => due.to_millis().to_int()
    Idle(waiting=_) => -2
  }
}
```

An event from the host enters through a sync operation of a contract value,
such as `Queue::try_put`, and the host then calls the step. A Node.js host
drives the program like this:

```js
start();
const first = step(0); // reports a wait until time 20
await new Promise((resolve) => setTimeout(resolve, 25));
step(25); // the timer fired: the main task continues
put_event(7); // a sync event into the queue
step(25); // the waiting task takes the event and ends
result_code(); // 107
```

The full fixture, with its Node.js host file, is in
`tests/runtime-drivers/pump/`.

## A stalled run is a typed failure

In a virtual-time run or a blocking run, no code outside the run can give a
wake-up. When the main task waits, no task is ready and no timer exists, the
run raises the typed failure `StallError` with the count of waiting tasks.
The pump does not: its host can still bring an event.

## Work that does not wait needs no driver

An operation of the contract that async code calls outside a driver first
runs the ready tasks until none is ready, with no clock change. If the
operation can then end, it ends. If it must still wait, its caller stays
suspended, and the program does not stop. A command of
`hosting.run_embedded` on wasm-gc uses this rule: a command that does not
wait ends, and a command that waits fails with the typed failure
`CommandSuspended`.

Do not call `hosting.run_embedded` inside a driver task. The embedded host
runs its command with no driver, on the one engine of the program: inside a
driver task, the command cannot run the ready tasks, and its waits suspend
the driver task. Run it from sync host code only.

## The mediator and the actors use the same drivers

The async mediator (`moonrockz/moon-lander-mediator/async`) and the actor
runtime (`moonrockz/moon-lander-actors/runtime`) run on the contract. On
wasm-gc, a publish whose handlers wait, a timeout middleware, and an actor
`ask` that waits all need one of the drivers above. In a command of
`hosting.run_embedded` without a driver, their work that does not wait runs,
and a wait ends the run with `CommandSuspended`.
