---
name: test-director
description: Directs Moon-Lander testing strategy, verification mode selection and test execution. Strict mode is the default. Focused mode (one capability, its check task) and Rapid Prototyping mode (a fast inner loop) apply only on an explicit user signal. Use when you plan or run tests, choose what to verify before a push, or look for a suite or a command.
---

# Test director

This skill is the one source for testing strategy, verification modes and test
commands in Moon-Lander. The agent wrappers in `.claude/agents/`, `.codex/agents/`,
`.cursor/agents/` and `.github/agents/` only point here. Change the rules only under
`.agents/skills/test-director/`.

## Verification modes

| Mode | Activation | Scope | Process, browser and registry checks |
| --- | --- | --- | --- |
| **`Strict`** | **Default**. Always active unless the user opts out | The full workspace on four targets, each `check:<area>` task, lint, validate, script tests and builds | Required (`mise run check`, and the checks of the changed area that it does not run) |
| **`Focused`** | **Opt-in**: an explicit user signal and a named capability | Full unit, limit, law and acceptance rigor for one capability, on each of its targets, with its `check:<area>` task | Deferred until graduation |
| **`Rapid Prototyping`** | **Opt-in**: an explicit user signal | One thin slice, one target, filtered tests | Deferred until graduation |

- Never go from `Strict` to `Focused` or `Rapid Prototyping` without the user's word.
- A task that uses `Focused` or `Rapid Prototyping` MUST graduate to `Strict` before
  you push to a pull request, merge, or tick a task in `tasks.md`.

## Read on demand

Read only the reference that the task needs:

| When the task involves | Read |
| --- | --- |
| The rules of every mode: real assertions, denied warnings, flaky tests, isolation, graduation | `.agents/skills/test-director/references/non-negotiables.md` |
| The default mode: test layers, the gate before a push, the checks that `mise run check` does not run | `.agents/skills/test-director/references/strict-mode.md` |
| Opt-in work on one capability, and the capability table | `.agents/skills/test-director/references/focused-mode.md` |
| An opt-in fast inner loop and its graduation checklist | `.agents/skills/test-director/references/rapid-prototyping-mode.md` |
| Which suite tests what, target limits, and the exact commands | `.agents/skills/test-director/references/test-catalog-and-commands.md` |
| Domain types, testable design, test style and task scripts | `CODING_STANDARDS.md` |
| Workflow, hooks, CI rules and the tracker | `AGENTS.md`, `CONTRIBUTING.md` |
| The review checklist before a pull request | `.agents/skills/code-review/SKILL.md` |

## Workflow

1. **Select the mode.** Start in `Strict`. Change to `Focused` or
   `Rapid Prototyping` only when the user asks for it in words.
2. **Apply the rules of every mode.** Read `references/non-negotiables.md`. Never
   weaken an assertion, ignore a warning, or hide a flaky test behind a second run.
3. **Run the checks of the active mode.** Take the exact package, target and task
   from `references/test-catalog-and-commands.md`.
4. **Report the scope.** In `Focused` or `Rapid Prototyping`, state the mode, the
   capability or slice, the commands that you ran with their results, and each check
   that you deferred. In each mode, say which checks you could not run on your
   system, for example the browser suite without the installed engines.
5. **Graduate before you ship.** Complete the graduation checklist of the mode and
   pass the `Strict` gate before you push to a pull request, merge, or tick a task.
