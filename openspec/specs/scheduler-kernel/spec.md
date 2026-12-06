# scheduler-kernel Specification

## Purpose

The scheduler kernel runs cooperative tasks, timers and wake-ups in MoonBit only, on
each target, without an event loop. A driver gives it the time and gets the next
action. Thus the same tasks run under a test clock, a blocking loop or the loop of a
host.

Example: task A waits 10 ms, and task B does not wait.

```text
driver                         kernel
  run step, time 0   ------->  A starts and waits. B starts and ends.
                     <-------  wait until time 10
  run step, time 10  ------->  A continues and ends.
                     <-------  idle, no task waits
```

## Requirements

### Requirement: Ready tasks run in ready order

The kernel SHALL run one task at a time, and each task until it waits or ends. Tasks
SHALL run in the order in which they became ready. A task that yields SHALL continue
after each task that was ready before the yield.

#### Scenario: Start order
- **WHEN** a driver starts the tasks A, B and C and then runs the kernel
- **THEN** A, B and C start in that order

#### Scenario: A task yields
- **WHEN** task A yields while task B is ready
- **THEN** B runs before A continues

### Requirement: The driver supplies the time

The kernel SHALL read no clock and SHALL call no host function. Each run step SHALL
take the current time from its driver. A timer SHALL become ready when the supplied
time is at or after its due time. Timers SHALL become ready in due order, and timers
with the same due time in start order. A supplied time before the last one MUST NOT
move the time of the kernel back.

#### Scenario: Timers in due order
- **WHEN** task A waits 30 ms, task B then waits 10 ms, and the driver runs a step at time 30
- **THEN** B continues before A

#### Scenario: Equal due times
- **WHEN** task A and then task B wait 10 ms at the same time, and the driver runs a step at time 10
- **THEN** A continues before B

#### Scenario: A timer is not due
- **WHEN** a task waits 10 ms and the driver runs a step at time 9
- **THEN** the task does not continue

#### Scenario: The supplied time goes back
- **WHEN** a driver runs a step at time 20 and then a step at time 5, and a task then waits 10 ms
- **THEN** the task continues at time 30 and not before

### Requirement: A run step reports the next action

Each run step SHALL report one of three states: tasks are ready; no task is ready and
the earliest timer has a given due time; no task is ready and no timer exists. In the
third state, the report SHALL tell if a task still waits for a wake-up.

#### Scenario: A timer is next
- **WHEN** the only task waits 10 ms in a step at time 0
- **THEN** the step reports a wait until time 10

#### Scenario: All tasks ended
- **WHEN** each task ended
- **THEN** the step reports that it is idle and that no task waits

#### Scenario: A task waits for a wake-up
- **WHEN** the only task waits for a wake-up that no code gave
- **THEN** the step reports that it is idle and that one task waits

### Requirement: A run step does bounded work

A run step SHALL take a step budget and SHALL stop when it has continued that number
of tasks. It SHALL then report that tasks are ready. The budget SHALL be a checked
positive value. Its constructor SHALL reject other inputs with a typed error that
holds the input and the rule.

#### Scenario: The budget ends a step
- **WHEN** two tasks yield in a loop without end, and a driver runs a step with a budget of 100
- **THEN** the step returns after 100 task continuations and reports that tasks are ready

#### Scenario: Budget limits
- **WHEN** a caller makes a budget from zero, negative one, one and the largest Int
- **THEN** zero and negative one fail with a typed input error, and one and the largest Int succeed

### Requirement: Code outside a task wakes a waiting task

A task SHALL be able to wait for a wake-up with a value. Code outside the task SHALL
be able to give that wake-up. The wake-up SHALL make the task ready for the next run
step, and MUST NOT run the task during the call. A second wake-up of the same wait
SHALL have no effect.

#### Scenario: A wake-up between two steps
- **WHEN** a task waits for a wake-up, a step ends, and the driver then gives the wake-up with the value 7 and runs a step
- **THEN** the task continues in the second step with the value 7

#### Scenario: The wake-up does not run the task
- **WHEN** code gives a wake-up to a waiting task
- **THEN** the call returns before the task continues

#### Scenario: A second wake-up
- **WHEN** code gives two wake-ups, with the values 7 and 8, to one wait
- **THEN** the task continues one time with the value 7

### Requirement: A run with a virtual clock is deterministic

The kernel SHALL offer a run that needs no host. It SHALL run steps until no task is
ready and no timer exists. When no task is ready, it SHALL move its clock to the due
time of the earliest timer. Two runs of the same tasks SHALL give the same order of
events and the same end time.

#### Scenario: A long wait takes no real time
- **WHEN** a task waits 3,600,000 ms in a run with a virtual clock
- **THEN** the run ends without a real wait, and its clock shows 3,600,000

#### Scenario: Two runs
- **WHEN** a test runs the same three tasks with timers two times
- **THEN** the two runs record the same events in the same order and end at the same time

### Requirement: The kernel runs on each target without an event loop

The kernel package SHALL build on wasm, wasm-gc, js and native, and its tests SHALL be
sync tests that run on each of them. The package MUST NOT import
`moonbitlang/core/async`. A selected test leg that runs zero tests MUST NOT count as
a pass.

#### Scenario: Kernel test matrix
- **WHEN** the runtime check runs the kernel tests
- **THEN** each of the four target legs runs more than zero tests, and they pass

#### Scenario: The kernel imports the core async library
- **WHEN** the kernel package imports `moonbitlang/core/async`
- **THEN** `mise run validate` fails and names the package and the import
