# Rapid Prototyping mode (opt-in fast inner loop)

`Rapid Prototyping` mode makes the feedback time short while you try an idea, test a
design question or work on one thin slice. A spike in the first task group of an
OpenSpec change is the usual case.

All rules in `.agents/skills/test-director/references/non-negotiables.md` apply.

## Entry rule

Enter this mode only when the user asks for it in words. Examples:

- "rapid prototyping"
- "spike this first"
- "skip the full test matrix for now"

Never infer this mode from urgency or task size. Without the signal, stay in
`Strict`.

## What to say

In each status report in this mode, state:

1. **Mode:** `Rapid Prototyping`
2. **Checks run:** the exact commands, packages, targets and filters, with results
3. **Checks deferred:** each check that must run before graduation

## Inner-loop rules

### 1. One thin slice

- Work on the one package or path that answers the question.
- Keep the feedback at seconds.

### 2. One target

- Run the one target that fits the slice:
  - `--target js` or `--target native` for most library code.
  - `--target wasm-gc` when the question is the kernel engine harness or a runtime
    driver: only that target runs them.
  - `--target wasm` or `--target wasm-gc` for the embedded host.
  - `--target native` for processes, signals, the file system and the plugin ABI.
- Defer the other targets until graduation.

### 3. Package and filter

- Check only the touched package, with warnings denied:
  ```shell
  mise exec -- moon check <path> --deny-warn --target <target>
  ```
- Run only the touched package, and filter the tests with `-f`:
  ```shell
  mise exec -- moon test <path> --target <target> -f "*<pattern>*"
  ```
- `moon test <path>` runs only the package at that path, not its sub-packages. Give
  each touched package.
- Do not run `mise run test` or `mise run check` in the inner loop.

### 4. Defer the slow checks

Defer these until graduation:

- The other targets, and the `check:<area>` task on all targets
- Checks that start child processes, browsers, other runtimes or registry consumers
- `mise run check`

### 5. Tests in a prototype

- Write real assertions that answer the question. Do not write placeholder
  assertions.
- A spike can leave the limit tests, the laws and the acceptance scenarios for
  graduation.
- Code from a spike is not production code until it passes the graduation
  checklist. Say so in the report.

## Graduation checklist (`Rapid Prototyping` to `Strict`)

Complete each item that applies before you push to a pull request, merge, or tick a
task:

- [ ] Test each rule of each smart constructor on each side of the limit.
- [ ] Add or update the property tests, and the scenarios under
      `tests/<area>-acceptance/` that the spec needs.
- [ ] Add each new package path to the check script of its area, where the area
      has one, so a target leg with zero tests fails.
- [ ] Regenerate each generated file that the change affects.
- [ ] Format with `mise run format`.
- [ ] Pass `mise run lint` and `mise run validate`.
- [ ] Pass `mise run check`.
- [ ] Pass each check of the changed area that `mise run check` does not run. See
      `strict-mode.md`.
- [ ] Review the full diff against `.agents/skills/code-review/SKILL.md`.
- [ ] State in the report that verification graduated to `Strict`, and name each
      check that did not run on your system.
