# Proposal: Add a runtime module with a scheduler kernel for wasm-gc

## Why

A Moon-Lander library that waits uses `moonbitlang/core/async`. That library has no
event loop on wasm-gc. A timer, a task group and a cancellation check stop the
program there. Thus the actor runtime does not build for wasm-gc, and the async
mediator can only run handlers that do not wait
(`add-mediator-async-wasm-gc-operations`). Each package that wants wasm-gc must hold
its own target conditions and its own second implementation.

Example: a library has an actor that replies after a wait of 50 ms. It runs on
native, js and wasm. An application for a browser builds for wasm-gc, and it cannot
import that library.

The language is not the cause. A probe ran a scheduler in MoonBit only, on two
compiler intrinsics, with sync tests on all four targets. It made 1,000,000 task
switches in 16 ms to 21 ms on wasm-gc. A second probe compiled one consumer source
on all four targets against a package that gives `moonbitlang/core/async` on three
targets and that scheduler on wasm-gc. The owner chose this direction: one contract,
two engines.

## What Changes

- A new framework module, `moonrockz/moon-lander-runtime` in `pkgs/runtime`. The name
  is provisional. It is the twelfth framework module and the sixteenth published
  library. It imports only the MoonBit core library.
- Its root package is the async contract of the framework: the task, time,
  cancellation and coordination operations of `moonbitlang/core/async` that the
  framework libraries use, with the same names and signatures.
  - On native, js and wasm, the contract is `moonbitlang/core/async` itself. The
    package gives its functions and types again, with no wrapper.
  - On wasm-gc, the contract runs on a new engine.
- A `kernel` package: a scheduler in MoonBit only, with a ready queue, timers and
  wake-ups. A driver gives it the time and gets the next action. It builds and has
  sync tests on all four targets.
- A `driver` package for wasm-gc: a virtual-time driver for tests, a blocking driver
  for a program, and a host pump for a host that owns the loop, such as a browser.
- With no driver on wasm-gc, work that does not wait still ends. A wait leaves the
  caller suspended and does not stop the program.
- One list of conformance scenarios runs against the two engines.
- `moonrockz/moon-lander-mediator/async` uses the contract. Its target conditions for
  the timeout and topic operations go away. On wasm-gc under a driver, handlers
  overlap and the timeout middleware ends a slow step.
- `moonrockz/moon-lander-actors/runtime` uses the contract, and builds and tests on
  wasm-gc.

No public API changes on native, js or wasm. On these targets, each contract type is
the type of `moonbitlang/core/async`.

## Capabilities

### New Capabilities

- `scheduler-kernel`: the scheduler that runs tasks, timers and wake-ups with the
  time as an input, on each target, without an event loop.
- `async-runtime`: the async contract of the framework, the engine for each target,
  the drivers for wasm-gc, and the conformance of the two engines.

### Modified Capabilities

- `framework-modules`: the module set, the dependency direction, the shared version
  and the async runtime rule include the runtime module.
- `framework-publication`: sixteen libraries publish, and the actor runtime consumer
  builds on wasm-gc.
- `mediator-async`: the timeout and topic operations wait on wasm-gc under a driver.
- `actors`: the actor runtime supports wasm-gc.
- `actor-runtime-events`: the runtime events run on wasm-gc.

## Tracking

- `lander-5pr`: the exploration of wasm-gc support. Its notes hold the survey of the
  packages and the results of the two probes.
- This change builds on `add-mediator-async-wasm-gc-operations`. That change lands
  first. See the design, decision MIG-1.
- Make the epic and one story bead for each task group after the owner approves the
  change.

## Out of scope

- Our scheduler as the engine on native, js or wasm. That needs a bridge to the I/O
  of `moonbitlang/core/async`, because a task of one scheduler cannot call the I/O
  of a different scheduler.
- I/O on wasm-gc: files, sockets, standard streams, processes and signals. Thus the
  logging runtime, the SignalR server and client, the hubs, and the plugin host,
  process and worker packages do not get wasm-gc in this change.
- The hosting packages. The console host and `hosting.run_embedded` do not change.
- The embedded host on wasm. The timeout and topic operations still need the event
  loop of Moonrun there.
- The parts of `moonbitlang/core/async` that no framework library uses: `all`, `any`,
  `retry`, `spawn_loop`, `Lazy`, `Timer` and the deadlock handler.
- More than one thread. The kernel runs one task at a time.
- A bridge from a JavaScript `Promise` to a task, which `config/browser` needs.

## Impact

- New: `pkgs/runtime` (root, `kernel`, `driver`), `tests/runtime-conformance`, a
  registry consumer, and the task `check:runtime`.
- `pkgs/mediator/async` and `pkgs/actors/runtime`: imports, target lists, tests for
  wasm-gc and documentation. `moon.mod` of mediator and actors imports the runtime
  module.
- `moon.work`, `scripts/validate-packages.mbtx`, `scripts/versions.mbtx`,
  `scripts/publish.mbtx`, `scripts/check-framework-registry.mbtx`,
  `scripts/check-mediator.mbtx` and the actor check script.
- `AGENTS.md`, `README.md`, `CONTRIBUTING.md` and the docs site: twelve modules,
  sixteen libraries, and the rule for async work.
- Two compiler intrinsics, `%async.suspend` and `%async.run`, in one file of the
  kernel package. They are not public API of the toolchain. `hosting` already uses
  two intrinsics in one file with the same risk.
- Five main specs, listed above, and two new ones.
