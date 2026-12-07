# Moon-Lander

Read `README.md` for the workspace layout and commands. Moon-Lander is a MoonBit
application framework with no UI package. Moonbase owns its UI and desktop shell.

## Read on demand

This file holds the rules of every task. Read these references when your task enters
their area:

| When your task involves | Read |
| --- | --- |
| Writing, designing or refactoring MoonBit code, tests or task scripts | [CODING_STANDARDS.md](CODING_STANDARDS.md) |
| I/O outside `moonbitlang/core/async`: a TypeScript adapter, a C stub, Zig, C# or the frozen Moonx runtime | [CODING_STANDARDS.md, section 8](CODING_STANDARDS.md#8-approved-boundary-exceptions) |
| A new module, package or import between modules | [CODING_STANDARDS.md, section 7](CODING_STANDARDS.md#7-module-boundaries) |
| MoonBit syntax, `moon` and `moon ide` tooling, `.mbt.md` and `.mbtx` conventions | [.agents/skills/moonbit-agent-guide/SKILL.md](.agents/skills/moonbit-agent-guide/SKILL.md) |
| Planning or running tests, what to verify before a push, where a suite is | [.agents/skills/test-director/SKILL.md](.agents/skills/test-director/SKILL.md) |
| Reviewing a diff, a branch or a pull request | [.agents/skills/code-review/SKILL.md](.agents/skills/code-review/SKILL.md) |
| An OpenSpec change, beads, landing a pull request, a release | [CONTRIBUTING.md](CONTRIBUTING.md) |
| The words of the domain | [CONTEXT.md](CONTEXT.md) |
| The shared OpenSpec schema and its tools | [openspec/README.md](openspec/README.md) |
| Cross-builds with zig-cross | "Cross-builds with zig-cross" in [README.md](README.md) |
| What a test suite covers | The catalog of the test-director skill, then [tests/README.md](tests/README.md) |

The MoonBit guide is upstream text. When it and this repository disagree, for example
on the language of a task script, this file and `CODING_STANDARDS.md` win.

## Working preferences

- Use compilers, linters, formatters, static analyzers, and focused tests for the
  issues they can determine. Reserve manual reasoning for behavior, requirements,
  architecture, performance, and concurrency.
- `.dev/` is the gitignored area for new working documents: specs, plans, notes,
  scratch scripts and their output. Put a plan at
  `.dev/docs/superpowers/plans/YYYY-MM-DD-<topic>-plan.md` and a design note at
  `.dev/docs/superpowers/specs/YYYY-MM-DD-<topic>-design.md`. Never `git add` a file
  under `.dev/`.
- `docs/superpowers/` is the older place for these documents, and a tool can still
  write there. Keep `docs/superpowers/` design and implementation plans local. Never stage or
  commit them. Add that path to `.git/info/exclude` when needed, without changing
  the tracked `.gitignore`. Preserve local files if removing them from an unpushed
  commit.
- A plan for an OpenSpec change is scratch work. The requirements and `tasks.md` of
  the change win when they and the plan disagree, and `tasks.md` is the record of
  progress.

## Planning and specifications

- Follow `CONTRIBUTING.md` for the OpenSpec and beads workflow. Changes to behavior,
  public APIs or requirements start as an OpenSpec change in `openspec/changes/`.
- Each task group in a change's `tasks.md` is one beads story; its `Bead:` line holds
  the ID. Tick the tasks in `tasks.md` in the pull request.
- Landing a pull request includes the tracker state. Follow "Land a change" in
  `CONTRIBUTING.md`: the last group's pull request archives the change; after the
  merge, close the beads with the PR and merge SHA, close a finished epic, and sync.
- Run `mise exec -- openspec validate --all --strict` after you edit `openspec/`.

## Toolchain and tasks

- Pin tools in `.config/mise/config.toml`. Run `mise trust` and `mise install`.
- Expose automation as mise tasks. Prefer a file task in `.config/mise/tasks/`. A
  `[tasks]` entry in `.config/mise/config.toml` is the last choice.
- Prefer MoonBit for the logic (`scripts/*.mbtx`, run with `moonx`, with pinned
  imports), then Python, then shell.
- Run tasks through mise, or run a script directly as
  `moonx scripts/toolchain.mbtx scripts/<name>.mbtx`.
- Library, test and fixture packages use `moonbitlang/core/async`, or the
  `moonrockz/moon-lander-runtime` contract that selects it, never the standalone
  `moonbitlang/async` module.
- Use `moonbitlang/core/async` for process and filesystem operations. Propagate
  failures through nonzero exit codes. Each other way to do I/O is an approved
  boundary exception with a narrow scope. Read
  [CODING_STANDARDS.md, section 8](CODING_STANDARDS.md#8-approved-boundary-exceptions)
  before you touch a TypeScript adapter, a C stub, Zig, C# or `pkgs/moonx/runtime/`,
  and do not add an exception without the owner.
- Put libraries under `pkgs/` and executables under `apps/`. Register modules in
  `moon.work`. Add acceptance suites under an unpublished `tests/` module when
  there is behavior to test.
- The root `moon.mod` is the version source of truth. Keep member versions and
  source version strings aligned using `scripts/versions.mbtx`.

The full rules for task scripts, generated files, zig-cross and each exception are in
[CODING_STANDARDS.md](CODING_STANDARDS.md).

## Coding standards

All rules for architecture, domain types, errors, tests and task scripts are in
[CODING_STANDARDS.md](CODING_STANDARDS.md). Read it before you design or write code.
The core rules:

- Do not use primitive obsession. Parse, do not validate. Make invalid states
  unrepresentable. A value with rules has a type with private fields and a smart
  constructor, for example `AppName::parse(text) -> AppName raise NameError`. Parse
  one time at the boundary. Use an enum for a fixed set of cases. A parse failure is
  a typed `suberror`. Test each rule on each side of the limit.
- Prefer pure domain functions, explicit inputs, immutable public values, and
  typed alternatives. Keep I/O in host adapters and other boundary code.
- Prefer designs that are naturally testable: work described as values, with time,
  randomness and I/O as explicit inputs. In async tests, use acknowledgements for
  ordering. Use a sleep only for a real deadline test.
- Benchmarks are local tools. Run them through a manual mise task, never in
  `mise run check`, CI or the release workflow.

## Verification

`Strict` is the default verification mode. `Focused` mode (one capability and its
`check:<area>` task) and `Rapid Prototyping` mode (a fast inner loop) apply only on an
explicit user signal, and must graduate to `Strict` before a pull request, a merge or
a ticked task. The modes, the gate and the suite catalog are in
[.agents/skills/test-director/SKILL.md](.agents/skills/test-director/SKILL.md).

Run `mise run check` after changes. It runs lint, workspace and version validation,
tests for `wasm`, `wasm-gc`, `js`, and `native`, the area checks, task script tests,
and builds. Some checks of an area are not in it: see "What `mise run check` does not
run" in
[strict-mode.md](.agents/skills/test-director/references/strict-mode.md). Run `mise run test:native-zig` and
`mise run build:cross` when changing native toolchain integration.
Install Lefthook with `mise run hooks:install`. Run `mise run format` before
committing MoonBit changes. Commit the `pkg.generated.mbti` files that `mise run lint`
writes; lint fails when one is new or changed and not staged. Use Conventional Commits
without AI attribution. Never use `--no-verify`.

A flaky test is a bug. Make a bead for it and correct the cause. Do not only run the
job again.

## CI checks

- `ci-ok` is the aggregate check of a pull request. Add each new job of
  `.github/workflows/ci.yml` to `needs` of `ci-ok`.
- The Release workflow runs `mise run check` again on `main` before it publishes. A
  failure there comes after the merge of the release pull request, so pass the full
  gate before you open one.
- A job on macOS or Windows is the only proof of behavior on that system. A
  cross-built program is not proof.
- Do not merge with failed or pending required checks. Only the owner decides a
  merge that bypasses a check.

## Review guidelines

Review each change against this file and `CODING_STANDARDS.md`. The full checklist is
the skill `.agents/skills/code-review/SKILL.md`. It is the one source for every agent
tool: the `code-reviewer` agents in `.claude/agents/`, `.cursor/agents/`,
`.codex/agents/` and `.github/agents/` only point to it. A tool without one of
these formats reads the skill file directly. Change the checklist only in the
skill. Report these as problems:

- A raw primitive for a domain value that has rules, a check that repeats rules after
  a parse, or a public way to make a value that breaks its rules (Domain types).
- I/O outside host adapters and drivers, or mutable public state.
- Behavior, a public API or a requirement that changes without an OpenSpec change,
  or code that disagrees with the spec, the design or the ticked tasks.
- Library code that does not build and test on `wasm`, `wasm-gc`, `js` and `native`,
  or a `warnings` override in `moon.pkg` without a comment that gives the reason and
  when to remove it.
- A changed public API without its `pkg.generated.mbti` update.
- A design that is not naturally testable, or a benchmark in `mise run check`, CI or
  the release workflow (Testable design).
- A weakened or skipped assertion, a target leg that can pass with zero tests, or a
  flaky test without a bead.

## Agents and skills

Each skill under `.agents/skills/` is the one source of its rules. An agent wrapper
holds no rules of its own. Change a rule only in the skill.

| Role | Skill | Claude Code | Codex | Cursor | GitHub Copilot |
| --- | --- | --- | --- | --- | --- |
| Code reviewer | `.agents/skills/code-review/` | `.claude/agents/code-reviewer.md` | `.codex/agents/code-reviewer.toml` | `.cursor/agents/code-reviewer.md` | `.github/agents/code-reviewer.agent.md` |
| Test director | `.agents/skills/test-director/` | `.claude/agents/test-director.md` | `.codex/agents/test-director.toml` | `.cursor/agents/test-director.md` | `.github/agents/test-director.agent.md` |

Claude Code and Grok read the `test-director`, `moonbit-agent-guide` and `openspec-*`
skills through the links in `.claude/skills/` and `.grok/skills/`. The `code-review`
skill has no link there, because Claude Code has a command of that name: the
`code-reviewer` agent reads the skill file. Each other tool reads `.agents/skills/`
directly. The Copilot coding
agent installs the pinned toolchain with `.github/workflows/copilot-setup-steps.yml`.

## Publishing

The framework is thirteen modules, and each imports only the modules below it
(`mise run validate` checks this). The module list and the import rules are in
[CODING_STANDARDS.md, section 7](CODING_STANDARDS.md#7-module-boundaries). The module
names are provisional.
Do not add UI packages or a separate regolith module. One exception: the unpublished
docs tool `apps/site` can use Rabbita. No other module can import it, and the
published library stays UI-free. Consume `zig-cross` through
`moonx`; do not vendor it. Ask before cutting a GitHub release or publishing to
mooncakes.io. Releases run only through `.github/workflows/release.yml`, which
publishes when an owner-approved version change merges to `main`; never publish
from a workstation.

## Shared OpenSpec configuration

Use the shared `html-design` schema for new changes. Read `openspec/README.md`
and `openspec/config.yaml`; repository-local tracking and approval rules still apply.
The files under `openspec/schemas/html-design/` are managed by Mission Control's
tools CLI (`mission-control-tools`, pinned in `.config/mise/config.toml`). Change the
shared source and reinstall with `mission-control-tools openspec install` instead of
editing these snapshots. Run `mise run openspec:verify` after configuration changes.
OpenSpec artifacts are committed project documentation; existing scratch-document
rules continue to apply to local notes. Existing changes retain their own schema.
