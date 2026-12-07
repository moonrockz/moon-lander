# async-runtime Specification

## Purpose

The async runtime is the one set of task, time, cancellation and coordination
operations that Moon-Lander libraries use. It selects `moonbitlang/core/async` on
native, js and wasm, and the scheduler kernel on wasm-gc. Thus a library has one
source and one behavior on four targets.

Example: this function has no target condition. On native, js and wasm it runs on the
event loop of `moonbitlang/core/async`. On wasm-gc it runs under a driver of the
runtime. On each target the events are `a1`, `b1`, `a2`, `b2`.

```moonbit
pub async fn demo() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(() => { log.push("a1"); @runtime.pause(); log.push("a2") })
    group.spawn_bg(() => { log.push("b1"); @runtime.sleep(5); log.push("b2") })
  })
  log
}
```

## Requirements

### Requirement: One contract on four targets

The runtime SHALL give the same public names and signatures on wasm, wasm-gc, js and
native for these operations: task groups and tasks, yield, sleep and the clock, time
limits, the cancellation check, cancellation handling, protection from cancellation,
and the mutex, condition, queue and semaphore values. A package that uses them MUST
need no target condition.

#### Scenario: A four-target package uses the contract
- **WHEN** a package without a target condition uses each operation of the contract
- **THEN** `moon check --deny-warn` passes for it on wasm, wasm-gc, js and native

### Requirement: The target selects the engine

On native, js and wasm, the contract SHALL be the functions and types of
`moonbitlang/core/async` themselves, with no wrapper type. On wasm-gc, the contract
SHALL run on the scheduler kernel, and the runtime MUST NOT import
`moonbitlang/core/async` there. The build target SHALL be the only selector of the
engine.

#### Scenario: A core value passes unchanged
- **WHEN** code for native gives a queue that `moonbitlang/core/async` made to a function that takes the queue type of the contract
- **THEN** the code builds with no conversion

#### Scenario: Core I/O in a contract task
- **WHEN** a task that the contract started on native reads a file with `moonbitlang/core/async`
- **THEN** the read completes as it does in a task that `moonbitlang/core/async` started

#### Scenario: No core async library on wasm-gc
- **WHEN** a program for wasm-gc imports the runtime
- **THEN** the packages of its build hold no package of `moonbitlang/core/async`

### Requirement: A task group ends after its tasks

A task group SHALL end only after each task that it started ends. When a task fails,
the group SHALL cancel its other tasks, wait for them, and then raise that failure. A
task with the no-wait option MUST NOT keep the group open: the group SHALL cancel it
when the other work ends. A failure of a task with the allow-failure option MUST NOT
fail the group.

#### Scenario: Tasks overlap
- **WHEN** a group starts task A, which records `a1`, yields and records `a2`, and task B, which records `b1`, waits 5 ms and records `b2`
- **THEN** the record is `a1`, `b1`, `a2`, `b2`, and the group ends after `b2`

#### Scenario: A task fails
- **WHEN** a group starts task A, which waits 1,000 ms, and task B, which raises an error
- **THEN** A gets a cancellation at its wait, and the group raises the error of B after A ends

#### Scenario: A no-wait task
- **WHEN** a group starts a task with the no-wait option that waits without end, and the body of the group ends
- **THEN** the group cancels that task and ends without an error

#### Scenario: An allowed failure
- **WHEN** a group starts a task with the allow-failure option, and that task raises an error
- **THEN** the other tasks continue, and the group ends without that error

#### Scenario: Group cleanup
- **WHEN** a group has two cleanup steps, and its tasks end
- **THEN** the cleanup steps run after the last task ends, the second one first

### Requirement: Cancellation arrives at a wait

Cancellation SHALL be cooperative. A cancelled task SHALL get the cancellation at its
current wait or at its next wait, and the cancellation check SHALL be true from that
time. Code that does not wait MUST NOT be interrupted. A protected step SHALL run to
its end before the cancellation continues.

#### Scenario: A waiting task is cancelled
- **WHEN** a task waits on an empty queue, and its owner cancels it
- **THEN** the wait ends with the cancellation, and the task takes no later value from the queue

#### Scenario: Code that does not wait
- **WHEN** an owner starts a task and cancels it before its first run, and the task records ten values without a wait and then gives a value
- **THEN** the task records all ten values, its cancellation check is true, and a wait for its result gives its value

#### Scenario: A protected step
- **WHEN** a cancelled task runs a protected step that waits 10 ms and records a value
- **THEN** the step records the value, and the cancellation continues after the step

#### Scenario: The result of a task that a cancellation ended
- **WHEN** a caller waits for the result of a task that a cancellation ended at a wait
- **THEN** the wait fails with the typed error for a cancelled task

### Requirement: Time limits follow the clock of the engine

A sleep SHALL end at or after its time on the clock of the engine. On a real host
clock, which counts whole milliseconds, a sleep MAY end at most 1 ms before its time;
on a virtual clock it MUST NOT end early. A time limit SHALL cancel a step that does
not end in time, wait until the step ends, and then raise the given error. Its
optional form SHALL give no value in that case. A step that ends in time SHALL give
its result or its error unchanged.

#### Scenario: The step is too slow
- **WHEN** a step waits 1,000 ms inside a time limit of 50 ms with a given error
- **THEN** the step gets a cancellation at 50 ms on a virtual clock, or at or after 49 ms and before 1,000 ms on a real host clock, and the limit raises the given error

#### Scenario: The step ends in time
- **WHEN** a step waits 10 ms inside a time limit of 1,000 ms and gives a value
- **THEN** the limit gives that value

#### Scenario: The optional form
- **WHEN** a step waits 1,000 ms inside an optional time limit of 50 ms
- **THEN** the limit gives no value and raises no error

#### Scenario: The clock moves with a sleep
- **WHEN** a task reads the clock, sleeps 20 ms and reads the clock again
- **THEN** the second value is 20 or more above the first on a virtual clock, and 19 or more on a real host clock

### Requirement: Coordination values wake waiters in order

The mutex, condition, queue and semaphore SHALL wake waiting tasks in the order in
which they began to wait. A cancelled waiter SHALL leave the wait and MUST NOT take a
later wake-up. The operations of these values that do not wait SHALL also work from
code outside a task.

#### Scenario: A queue gives a value to a waiting task
- **WHEN** task A waits for a value from an empty queue, and task B puts the value 7
- **THEN** A continues with 7

#### Scenario: Waiters in order
- **WHEN** tasks A, B and C wait for a mutex in that order, and the holder releases it three times
- **THEN** A, then B, then C get the mutex

#### Scenario: A semaphore limit
- **WHEN** five tasks each acquire a semaphore of two, wait 10 ms and release it
- **THEN** no more than two tasks hold the semaphore at one time

#### Scenario: A condition wakes all waiters
- **WHEN** three tasks wait on a condition, and code broadcasts it
- **THEN** the three tasks continue

#### Scenario: A cancelled waiter
- **WHEN** task A and then task B wait for a value from a queue, A is cancelled, and code puts one value
- **THEN** B gets the value

#### Scenario: A closed queue
- **WHEN** a task waits for a value from a queue, and code closes the queue
- **THEN** the wait fails with the typed error for a closed queue

### Requirement: The two engines give the same results

One list of conformance scenarios SHALL run against the core engine on wasm, js and
native, and against the kernel engine on wasm-gc. Each scenario SHALL record the same
events in the same order on each engine. A leg that runs zero scenarios MUST NOT
count as a pass.

#### Scenario: Conformance matrix
- **WHEN** the runtime check runs the conformance scenarios
- **THEN** each of the four target legs runs each scenario, and each scenario passes

#### Scenario: An engine gives a different result
- **WHEN** a scenario records a different order of events on wasm-gc
- **THEN** the runtime check fails and names the scenario and the target

### Requirement: Virtual-time driver on wasm-gc

On wasm-gc, the runtime SHALL offer a driver that runs a main task to its end from
sync code, with a virtual clock. When no task is ready, it SHALL move the clock to
the due time of the earliest timer. It SHALL give the result or the failure of the
main task.

#### Scenario: A long wait in a test
- **WHEN** a sync test runs a main task that sleeps 3,600,000 ms and gives 42
- **THEN** the run gives 42 without a real wait, and the clock of the task shows the 3,600,000 ms

#### Scenario: The main task fails
- **WHEN** the main task raises an error
- **THEN** the run gives that error unchanged

### Requirement: Blocking driver on wasm-gc

On wasm-gc, the runtime SHALL offer a driver that runs a main task to its end from
sync code, with the real clock of the host. It SHALL give the result or the failure
of the main task, and SHALL return only after each task that the main task started
ended.

#### Scenario: A program with a timer
- **WHEN** a program for wasm-gc runs a main task that sleeps 20 ms and prints a line
- **THEN** the line shows 20 ms or more after the start, and the program then ends

### Requirement: Host pump on wasm-gc

On wasm-gc, the runtime SHALL offer a driver for a host that owns the loop. Its run
step SHALL take the time of the host, do bounded work, never block, and report the
next action: run again, wait until a given time, or idle. A program SHALL be able to
start a main task before the first step and read its result after it ends.

#### Scenario: A timer through the host
- **WHEN** a main task sleeps 20 ms, and the host calls the step at time 0 and again at time 20
- **THEN** the first step reports a wait until time 20, and the main task continues in the second step

#### Scenario: An event from the host
- **WHEN** a main task waits for a value from a queue, the host puts a value into the queue from sync code, and then calls the step
- **THEN** the main task continues with that value in that step

#### Scenario: The step does not block
- **WHEN** the host calls the step while each task waits for a timer that is not due
- **THEN** the step returns at once and reports the due time

### Requirement: A stalled run is a typed failure

When the main task of a blocking run or of a virtual-time run waits, no task is ready
and no timer exists, the run SHALL end with a typed failure. It MUST NOT loop without
end, and MUST NOT report the main task as complete.

#### Scenario: A wait that nothing ends
- **WHEN** a main task waits for a value from a queue that no task fills
- **THEN** the run ends with the typed stall failure

### Requirement: Work that does not wait needs no driver on wasm-gc

On wasm-gc, an operation of the contract that async code calls outside a driver SHALL
run the started tasks until none is ready. If the operation can then end, it SHALL
end. If it must still wait, its caller SHALL stay suspended, and the program MUST NOT
stop. Outside a task, the cancellation check SHALL be false.

#### Scenario: A task group in the embedded host
- **WHEN** a command of `hosting.run_embedded` on wasm-gc starts two tasks in a group, and one of them yields
- **THEN** the two tasks end, and the command ends with their results

#### Scenario: A timer in the embedded host
- **WHEN** a command of `hosting.run_embedded` on wasm-gc sleeps 5 ms
- **THEN** the run ends with the typed suspension failure of the embedded host, and the program does not stop

#### Scenario: The cancellation check outside a task
- **WHEN** a command of `hosting.run_embedded` on wasm-gc reads the cancellation check
- **THEN** the check is false, and the program does not stop
