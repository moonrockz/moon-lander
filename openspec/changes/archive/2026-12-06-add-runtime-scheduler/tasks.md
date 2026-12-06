# Tasks: Add a runtime module with a scheduler kernel for wasm-gc

The owner approved the change on 2026-12-06. The epic is `lander-lx3`, and each group
names its story bead. The exploration bead is `lander-5pr`.

## 1. Tracer bullet: one task group on two engines

Bead: lander-lx3.1 (epic lander-lx3).

- [x] 1.1 Add the module `moonrockz/moon-lander-runtime` in `pkgs/runtime` with the packages root, `kernel` and `driver`, and register it in `moon.work`, `scripts/versions.mbtx` and the allowlist of `scripts/publish.mbtx`. Verify with `mise run validate:versions` and the script test of the allowlist, which then holds sixteen libraries.
- [x] 1.2 Add the rules of the runtime module to `scripts/validate-packages.mbtx`: twelve modules, no framework import in runtime, no `moonbitlang/core/async` in `kernel`, a target condition on that import in the root package, and runtime as a permitted import of mediator, actors and the umbrella only. Verify with a script test for each scenario of "Runtime dependency direction" and with `mise run validate`.
- [x] 1.3 Write the first kernel: a scheduler value with a ready queue, a timer heap, a run step that takes the time, and a run with a virtual clock. Bind the two compiler intrinsics in one file. Verify with sync tests for "Ready tasks run in ready order" and "Timers in due order" that pass with `moon test` on wasm, wasm-gc, js and native.
- [x] 1.4 Give `with_task_group`, `TaskGroup::spawn_bg`, `pause`, `sleep` and `now` in the root package: from `moonbitlang/core/async` on native, js and wasm, and on the kernel on wasm-gc. Add the virtual-time driver to `driver`. Verify that `moon check --deny-warn` passes for the three packages on each target.
- [x] 1.5 Add `tests/runtime-conformance` with the scenario "Tasks overlap" as a public async function, the core harness for wasm, js and native, and the kernel harness for wasm-gc. Verify that each of the four legs runs the scenario and records `a1`, `b1`, `a2`, `b2`.
- [x] 1.6 Add the task `check:runtime` as a file task with `scripts/check-runtime.mbtx`. It runs the kernel tests and the conformance legs, and fails when a leg runs zero tests. Add it to `mise run check`. Verify with a script test for the zero-test rule and with `mise run check:runtime`.
- [x] 1.7 Add the registry consumers of the runtime module to `scripts/check-framework-registry.mbtx`: kernel and contract on four targets, driver on wasm-gc. Verify with `mise run check:framework-registry`.
- [x] 1.8 Write `pkgs/runtime/README.mbt.md` with the operations that exist, and change the module and library counts and the async rule in `AGENTS.md`, `README.md` and `CONTRIBUTING.md`. Verify with `mise run format`, `mise run lint` and `mise run check`.

## 2. The kernel

Bead: lander-lx3.2 (epic lander-lx3).

- [x] 2.1 Add the kernel domain types: the time value, the step budget with a smart constructor and a typed error, and the report of a step with its three states. Verify with tests for zero, negative one, one and the largest Int, and for each scenario of "A run step reports the next action".
- [x] 2.2 Apply the step budget in the run step. Verify with the scenario "The budget ends a step" on four targets.
- [x] 2.3 Add the wait for a wake-up from code outside a task, with one effect for each wait. Verify with the three scenarios of "Code outside a task wakes a waiting task".
- [x] 2.4 Complete the time rules: equal due times in start order, a timer that is not due, and a supplied time that goes back. Verify with the scenarios of "The driver supplies the time" and "A run with a virtual clock is deterministic".
- [x] 2.5 Add the validation rule for compiler async intrinsics: outside test files, only the kernel package, `pkgs/hosting/run.embedded.mbt` and the frozen Moonx runtime bind one. Verify with a script test for each scenario of "Compiler async intrinsics stay in named files" and with `mise run validate`.
- [x] 2.6 Add a manual benchmark task `bench:runtime` for task switches and timers on each target. Keep it out of `mise run check`, CI and the release workflow. Verify that it runs and that `mise run check` does not start it.
- [x] 2.7 Describe the kernel and a small driver loop in the README, with the example as a test. Verify with `mise run check:runtime` that each of the four kernel legs runs more than zero tests.

## 3. The full contract on the kernel engine

Bead: lander-lx3.3 (epic lander-lx3).

- [x] 3.1 Add the conformance scenarios of "A task group ends after its tasks", and make them pass on the core harness first. Then add `spawn`, `Task`, the no-wait and allow-failure options, `add_defer` and `return_immediately` to the kernel engine. Verify that the scenarios pass on the four legs.
- [x] 3.2 Add the scenarios of "Cancellation arrives at a wait", and then the single wait function of the engine with cancellation, `is_being_cancelled`, `protect_from_cancel`, `handle_cancellation` and `WaitedTaskAlreadyCancelled`. Verify that the scenarios pass on the four legs.
- [x] 3.3 Add the scenarios of "Time limits follow the clock of the engine", and then `with_timeout` and `with_timeout_opt`. Verify that the scenarios pass on the four legs.
- [x] 3.4 Add the scenarios of "Coordination values wake waiters in order", and then `Mutex`, `Cond`, `Semaphore`, and `Queue` with its `Kind` and `QueueAlreadyClosed`. Verify that the scenarios pass on the four legs.
- [x] 3.5 Add three probes to `scripts/check-runtime.mbtx`: a scratch package that uses each contract name with no target condition and passes `moon check --deny-warn` on each target; a native package that gives a core queue to a function that takes the contract queue; and a check that the wasm-gc build of the root package holds no package of `moonbitlang/core/async`. Verify with `mise run test:scripts` and `mise run check:runtime`.
- [x] 3.6 Put the contract table in the README, with the rule that the core engine is the reference. Verify with `mise run lint` that the interface files are committed, and with `mise run check`.

## 4. The drivers and the run with no driver on wasm-gc

Bead: lander-lx3.4 (epic lander-lx3).

- [x] 4.1 Complete the virtual-time driver: the result or the failure of the main task, an empty scheduler at the start of each run, and the typed stall failure. Verify with the scenarios of "Virtual-time driver on wasm-gc" and "A stalled run is a typed failure".
- [x] 4.2 Add the blocking driver with the clock of the host and the typed stall failure. Add a program in `tests/` that sleeps 20 ms and prints a line. Verify that `scripts/check-runtime.mbtx` runs it for wasm-gc and that the line shows 20 ms or more after the start.
- [x] 4.3 Add the host pump: start a main task, run a step with the time of the host, read the result. Add a program in `tests/` that exports the start and the step, and a JavaScript host file for Node.js that uses `setTimeout` and puts one event into a queue. Verify that `scripts/check-runtime.mbtx` runs it and that the three scenarios of "Host pump on wasm-gc" pass.
- [x] 4.4 Apply the rule for a wait outside a task in the single wait function. Add wasm-gc tests with `hosting.run_embedded` to `tests/runtime-conformance`. Verify with the three scenarios of "Work that does not wait needs no driver on wasm-gc".
- [x] 4.5 Describe the three drivers, the processor use of the blocking driver, and the rule against `run_embedded` inside a driver task in the README and in a guide page of the docs site. Verify with `mise run check:site` and `mise run check`.

## 5. The async mediator on the contract

Bead: lander-lx3.5 (epic lander-lx3).

- [x] 5.1 Import the runtime module in `pkgs/mediator/moon.mod`, and replace `moonbitlang/core/async` with the contract in `pkgs/mediator/async`. Remove the private function pairs for wasm-gc and the target condition on the import. Verify that `moon check --deny-warn` passes on each target and that `pkg.generated.mbti` has no change of a public signature.
- [x] 5.2 Add the wasm-gc tests under the virtual-time driver to `tests/mediator-composition-acceptance`: handlers overlap, failures in add order, and the slow handler. Verify with `mise run check:mediator` that the wasm-gc leg runs them and that the legs of wasm, js and native are unchanged.
- [x] 5.3 Change the embedded test "A handler waits on wasm-gc" to the new result, where the second handler starts before the typed suspension failure. Add a MODIFIED delta for that scenario to `specs/mediator-async/spec.md` of this change, from the requirement that `add-mediator-async-wasm-gc-operations` put in the main spec. Verify with `mise exec -- openspec validate --all --strict`. Note: the requirement still lives in the un-archived change `add-mediator-async-wasm-gc-operations`, so this task edits the scenario in that change's own delta instead of adding a MODIFIED delta here.
- [x] 5.4 Change the README of the package: the differences table goes away, and a section names the driver that a wait needs on wasm-gc. Change the mediator registry consumer for the new dependency. Verify with `mise run check:framework-registry` and `mise run check`. Note: `mise run check` runs at task 7.1, because the task `check:plugin-abi` stops in this worktree (bug lander-gx6).

## 6. The actor runtime on wasm-gc

Bead: lander-lx3.6 (epic lander-lx3).

- [x] 6.1 Import the runtime module in `pkgs/actors/moon.mod`, replace `moonbitlang/core/async` with the contract in `pkgs/actors/runtime`, and add wasm-gc to its targets. Verify that the package builds on each target, and that `pkg.generated.mbti` differs only in the package path of the queue type.
- [x] 6.2 Move the bodies of the tests in `tests/actors-acceptance` into public async functions, with no change of content. Keep an `async test` harness for wasm, js and native. Verify after the move that these three legs run the same number of tests as before and pass.
- [x] 6.3 Add the kernel harness for wasm-gc with the virtual-time driver, the runtime event tests included, and the scenario "Actor runtime on wasm-gc". Change `scripts/check-actors.mbtx` to require nonzero actor tests and runtime event tests on four legs. Verify with `mise run check:actors`.
- [x] 6.4 Add the wasm-gc test for the scenario "Unsupported runtime target", which is now an actor that waits with no driver in `hosting.run_embedded`. Verify with `mise run check:actors` that the run ends with the typed suspension failure.
- [x] 6.5 Change the actor runtime registry consumer to four targets, and describe wasm-gc and its drivers in the actors README and guide. Verify with `mise run check:framework-registry` and `mise run check`. Note: `mise run check` runs at task 7.1, because the task `check:plugin-abi` stops in this worktree (bug lander-gx6).

## 7. Integration

Bead: lander-lx3.7 (epic lander-lx3).

- [x] 7.1 Run `mise run check`, `mise run check:framework-registry` and `mise exec -- openspec validate --all --strict` on the complete change. Verify that each one passes, and record a failure that is not from this change as a bead. Note: `mise run check` stops at `check:plugin-abi` in this worktree (bug lander-gx6, not from this change); every other sub-task ran one at a time and passed. `test:browser` cannot run here: the Playwright harness is not installed (bead lander-brh).
- [x] 7.2 Build a wasm-gc program in `tests/` that uses the async mediator and an actor under the blocking driver, and run it from `scripts/check-runtime.mbtx`. Verify that it prints the expected lines and that its build holds no package of `moonbitlang/core/async`. Note: the probe reads the compile steps of the build plan; the link step always carries the coroutine lowering and the stdio cores of the compiler, without an import.

## Workflow follow-up

- Follow AGENTS.md for review, archive, tracker closure and release approval.
- `add-mediator-async-wasm-gc-operations` lands before task group 5.
- The owner approved the decisions MOD-1, API-2, KRN-2 and KRN-3 of the design with the change.
