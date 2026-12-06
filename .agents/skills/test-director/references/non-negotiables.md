# Rules of every mode

These rules apply in `Strict`, `Focused` and `Rapid Prototyping`. Never relax them
for speed.

## 1. Real behavior

- Check the behavior that a caller sees, through public values.
- Never weaken, delete, skip, comment out or fake an assertion to make a test pass.
- Never say that work is done while an assertion fails or a behavior is known to be
  wrong.
- A snapshot that changes is a behavior change. Read the difference before you
  accept it.

## 2. Clean compilation

- Each touched package compiles with warnings denied:
  ```shell
  mise exec -- moon check <path> --deny-warn --target <target>
  ```
- Do not add a `warnings` override in `moon.pkg` without a comment that gives the
  reason and when to remove it.
- Commit the `pkg.generated.mbti` change of a changed public API. `mise run lint`
  fails when one is new or changed and not staged.

## 3. A target leg with zero tests is a failure

- `moon test` exits with 0 when a package has no test entry for a target, and the
  workspace run skips a package that does not support a target. Such a leg does not
  count as a pass.
- `check:runtime`, `check:mediator`, `check:actors`, `check:logging` and
  `check:sigstore` require a test count above zero for each of their paths and
  targets. When you add a package or a target in one of these areas, add its path to
  the check script.
- An area without such a task has no automatic check. Read the test count of each
  run.

## 4. A flaky test is a bug

- A test that fails one time and passes the next time has a fault in the test or in
  the code. Find the cause.
- Make a bead for it before you run the job again. A second run without a bead hides
  the fault.
- Use acknowledgements for ordering in async tests. Use a sleep only for a real
  deadline test.
- A test on a real host clock allows the rounding of that clock. A timer can end
  1 ms early on a clock of whole milliseconds. A virtual clock allows no rounding.
- Run suites that share fixture names one after the other, as
  `mise run check:moonx-retained` does.

## 5. Standards in test code

- Follow `CODING_STANDARDS.md` in tests, fixtures and harnesses: domain types, typed
  errors, explicit inputs.
- A value that a harness gives to a scenario is a typed value too. Use an enum for a
  fixed set of cases, not an integer or a string.

## 6. Formatting

- Run `mise run format` before you commit MoonBit code. Do not format with another
  command.
- Never use `--no-verify` to pass a hook.

## 7. Isolation and secrets

- Keep the state of a test in the test. In a Gherkin suite, keep it in the `World` of
  the scenario.
- A test that starts a process gives it its own temporary folder and its own ports,
  and stops it at the end. The task script owns the process lifecycle.
- A consumer check runs outside the checkout, with isolated caches and no workspace
  overrides.
- Never write a token or a credential into a fixture, a log or a snapshot. The
  mooncakes.io credentials exist only in the Release workflow.

## 8. Mode signals

- `Strict` is the default.
- Enter `Focused` or `Rapid Prototyping` only on an explicit user signal.
- In those modes, list the capability or slice, the checks that you ran and each
  check that you deferred.
- Graduate to `Strict` before you push to a pull request, merge, or tick a task in
  `tasks.md`.
