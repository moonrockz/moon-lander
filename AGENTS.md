# Moon-Lander

Read `README.md` for the workspace layout and commands. Moon-Lander is a MoonBit
application framework with no UI package. Moonbase owns its UI and desktop shell.

## Working preferences

- Use compilers, linters, formatters, static analyzers, and focused tests for the
  issues they can determine. Reserve manual reasoning for behavior, requirements,
  architecture, performance, and concurrency.
- Keep `docs/superpowers/` design and implementation plans local. Never stage or
  commit them. Add that path to `.git/info/exclude` when needed, without changing
  the tracked `.gitignore`. Preserve local files if removing them from an unpushed
  commit.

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
- Expose automation as mise tasks. Prefer a file task: an executable file in
  `.config/mise/tasks/`, where `check/plugin-abi` gives the task `check:plugin-abi` and
  `#MISE` comments hold the description and the dependencies. A `[tasks]` entry in
  `.config/mise/config.toml` is the last choice. Do not add one when a file task can do
  the work.
- Prefer MoonBit for the logic (`scripts/*.mbtx`, run with `moonx`, with pinned imports),
  then Python, then shell. A task that only calls one tool, such as `zig build`, calls it
  directly. `moonx` rejects a shebang line, so a `.mbtx` file cannot be a file task itself:
  its file task is a short shell file that runs
  `exec moonx scripts/toolchain.mbtx scripts/<name>.mbtx "$@"`.
- Run tasks through mise, or run a script directly as `moonx scripts/toolchain.mbtx scripts/<name>.mbtx`.
  Each MoonBit task bootstraps with `moonx` from PATH, so the global toolchain must accept the frontmatter import syntax; the wrapper puts the pin first for every nested call.
- Library, test and fixture packages use `moonbitlang/core/async`, or the
  `moonrockz/moon-lander-runtime` contract that selects it, never the standalone
  `moonbitlang/async` module: its versions after 0.22.5 do not validate on wasm-gc, and
  0.22.5 has its own thread pool that does not link next to the core runtime (bead
  `lander-8vs`). Only `apps/site` keeps the standalone module, at 0.22.11, because
  Telescope needs it. Task scripts use 0.22.11, which shares the core runtime.
- Use `moonbitlang/core/async` for process and filesystem operations. Propagate failures
  through nonzero exit codes. Exception: js file access in `moonrockz/moon-lander-config/host` uses the
  TypeScript adapter over `node:fs` in `pkgs/config/adapters/node/`, built with Bun
  through `scripts/build-node-adapter.mbtx`. Its test fixtures use a separate
  TypeScript entry point and generated test file. The js standard-error write of
  the hosting error report and the js signal listeners of
  `moonrockz/moon-lander-hosting/console` use a TypeScript adapter over `node:*` in
  `pkgs/hosting/adapters/node/`, with the same rules, built by the same script as a
  second entry point. The js console streams and log files of
  `moonrockz/moon-lander-logging-hosting-async/runtime` use a TypeScript adapter over
  `node:process` and `node:fs/promises` in `pkgs/logging-hosting-async/adapters/node/`,
  with the same rules and the same script. It covers only stream writes and the
  terminal check, `mkdir`, exclusive create, append, write, close, `readdir`, `lstat`
  and `unlink`, because `moonbitlang/core/async` has no js `fs` or `stdio`;
  native and wasm use `moonbitlang/core/async`. Do not use it for other Node.js I/O.
- The js WebSocket of `moonrockz/signalr/client` uses a TypeScript adapter in
  `pkgs/signalr/adapters/websocket/`, because `moonbitlang/core/async/websocket` has no js
  client. It uses only the global `WebSocket` of browsers, Node.js and Bun, imports
  nothing, and covers only open, send, receive and close. `scripts/build-websocket-adapter.mbtx`
  bundles it with Bun; `mise run check:websocket-adapter` rejects a stale bundle. Use
  `moonbitlang/core/async/http` for all HTTP requests of the client.
- The C# programs in `tests/signalr-dotnet` are private fixtures of the SignalR compatibility
  suite. They never publish, and no other C# code may enter the repository. mise pins their SDKs,
  `global.json` names the first one, and their packages are exact pins with lock files. Keep their
  hub and scenarios equal to `tests/signalr-contract` and `tests/signalr-scenarios`. The drivers
  for `@microsoft/signalr` are in `tests/signalr-js`. `scripts/check-signalr.mbtx` owns all process
  lifecycle; run `mise run check:signalr` after a change of `pkgs/signalr` or `pkgs/hubs`.
- Native signal handlers in `pkgs/hosting/console` use a C stub
  (`signal_stub.c`, a `native-stub`), because `moonbitlang/core/async` gives no SIGQUIT,
  no signal identity and no handler that runs during code that never yields. The
  stub does only async-signal-safe work. All other process and filesystem work stays
  with `moonbitlang/core/async`.
- The native plugin ABI of `moonrockz/moon-lander-plugins/abi` has one source, `abi.zig`, in
  the Zig package `pkgs/plugins/abi/`, the only Zig source of the published library. Change the
  ABI only there, then run `mise run build:plugin-abi`, which writes `moonlander_plugin.h` and
  `abi_layout.generated.mbt`; `mise run check:plugin-abi` rejects a stale file. Keep the
  package's `build.zig.zon` version equal to the shared version (`scripts/versions.mbtx`). Its
  minimum Zig version has one source, `build.zig.zon`, which `build.zig` reads; keep the Zig pin at
  or above it. An application never needs Zig. Zig test plugins live in
  `tests/plugins-native/zig/`, outside the MoonBit workspace; run `mise run check:plugins` after a
  change of `pkgs/plugins/abi`.
- The native plugin transport uses a C stub (`pkgs/plugins/abi/abi_stub.c`, a `native-stub`),
  because a MoonBit function cannot be a C function pointer in a table and a plugin thread cannot
  call into MoonBit. The owner approved it (design ABI-5). It only calls the function pointers of
  the service table, holds the host table with the allocator, the log buffer and the atomic wake
  flag, and copies bytes. No MoonBit object crosses to the plugin, and it does no process or file
  work.
- A worker program of `moonrockz/moon-lander-plugins/worker` uses a C stub
  (`pkgs/plugins/worker/signal_stub.c`, a `native-stub`) that makes the process ignore SIGINT and
  SIGTERM, and on Windows the console events Ctrl-C and Ctrl-Break, because core async can select
  its cancellation signals but cannot ignore a signal. The owner approved it (design ABI-5, WRK-4).
  `serve` installs it first and then clears the cancellation signals of core async. The stub does
  no other work. The host side, `moonrockz/moon-lander-plugins/process`, starts and ends workers
  with core `@process` only.
- The optional parent-only `moonrockz/moon-lander-moonx` driver uses the frozen,
  namespaced async 0.22.5 subset in `pkgs/moonx/runtime/`. This owner-approved
  compatibility boundary supplies original-signal observation on stock Moonx;
  it must never share an executable with canonical async. Its generated native
  stubs and Wasm ABI are upstream source, not a custom toolchain. Regenerate and
  verify it with `scripts/moonx-runtime.mbtx`; review its declared patches and
  provenance, and retain upstream types inside the frozen subtree. New facade
  and driver code follows all domain and I/O boundary rules. Run retained
  native and Wasm suites sequentially because upstream tests use shared `/tmp`
  fixture names. See `pkgs/moonx/RUNTIME.md` for licensing and the return path.
- Consult `zig-cross` doctor before you change the zig-cross pin, `ZIG_CROSS_RUNTIME`,
  `programs` in `scripts/cross-build.mbtx` or a cross-build CI job:
  `mise run doctor:zig-cross` (add `-- --json` for the `schema_version: 1` report), on
  each host OS that the change affects. Use the finding codes and `next_steps`, check
  them against the real programs, and record them in the pull request. `moonbitlang/core/async`
  does not cross-build to macOS or Windows, so hosting and the config host keep their
  native macOS and Windows CI legs. A cross-built Windows program is not proof of runtime behavior.
  See "Cross-builds with zig-cross" in `README.md`.
- Browser Web API calls may use TypeScript in `pkgs/config/adapters/browser/`,
  bundled with the pinned Bun browser target through moonx. The unpublished
  feasibility fixture and Playwright tests live under `tests/`; HTTP serving,
  installation, build and process lifecycle stay in MoonBit task scripts. No
  published package may contain selection UI or a Node browser shim.
- Put libraries under `pkgs/` and executables under `apps/`. Register modules in
  `moon.work`. Add acceptance suites under an unpublished `tests/` module when
  there is behavior to test.
- The optional module's thin `pkgs/moonx/launch` executable is an owner-approved
  placement exception for public stock Moonx artifact qualification. It calls
  the public driver, preserves opaque child argv/streams, and owns only command
  help/usage and not-started reporting. It must not copy process lifetime logic
  or application result schemas. The unpublished Windows console controller
  under `tests/moonx-console-controller` uses C only for isolated console
  creation/control unavailable in public spawn flags; async owns I/O and waits.
- The root `moon.mod` is the version source of truth. Keep member versions and
  source version strings aligned using `scripts/versions.mbtx`.
- Prefer pure domain functions, explicit inputs, immutable public values, and
  typed alternatives. Keep I/O in host adapters and other boundary code.

## Domain types

Do not use primitive obsession. Parse, do not validate. Make invalid states
unrepresentable.

- When a value has rules, make a type for it. Do not use a raw `String`, `Int`,
  `Array` or `Map` for it. Examples: names, prefixes, keys, paths, durations, ports
  and exit codes.
- Give each type a smart constructor, for example
  `AppName::parse(text) -> AppName raise NameError`. Keep the fields private, so the
  constructor is the only way to make a value. Do not use a `pub(all)` struct or a
  public tuple struct for a value that has rules.
- Parse one time, at the boundary where the raw value enters. After the parse, pass
  the type, not the raw value. Do not check the same rules again later.
- Use an enum for a fixed set of cases, not a string or an integer code.
- When a value is valid by construction, give a constructor that cannot fail, for
  example a constant (`ExitCode::success()`) or a value derived from another valid
  value (a default prefix from an `AppName`).
- A parse failure is a typed `suberror` that names the input and the rule it breaks.
- Test each rule of a smart constructor with values on each side of the limit.

## Testable design

Prefer designs that are naturally testable. A unit test should check behavior
through public values, without real time, real I/O or a running event loop where
possible.

- Describe work as values and let one small runtime run them, so a test can run
  the same value with a deterministic runner. Actor receives are the model.
- Give time, randomness and I/O as explicit inputs or host adapters.
- In async tests, use acknowledgements for ordering. Use a sleep only for a real
  deadline test.
- When two designs are otherwise equal, choose the one that a test can check
  without a scope, a task group or a host.
- Benchmarks are local tools. Run them through a manual mise task, never in
  `mise run check`, CI or the release workflow.

## Verification

Run `mise run check` after changes. It runs lint, workspace and version validation,
tests for `wasm`, `wasm-gc`, `js`, and `native`, task script tests, and builds.
Run `mise run test:native-zig` and `mise run build:cross` when changing native toolchain
integration.
Install Lefthook with `mise run hooks:install`. Run `mise run format` before
committing MoonBit changes. Commit the `pkg.generated.mbti` files that `mise run lint`
writes; lint fails when one is new or changed and not staged. Use Conventional Commits
without AI attribution.

## Review guidelines

Review each change against this file. The full checklist is the skill
`.agents/skills/code-review/SKILL.md`. It is the one source for every agent tool:
the `code-reviewer` agents in `.claude/agents/`, `.cursor/agents/`,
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

## Publishing

The framework is twelve modules: `moonrockz/moon-lander-core`,
`moonrockz/moon-lander-logging`, `moonrockz/moon-lander-runtime`,
`moonrockz/moon-lander-config`, `moonrockz/moon-lander-mediator`,
the optional `moonrockz/moon-lander-logging-hosting-async`, the optional
`moonrockz/moon-lander-actors`, `moonrockz/moon-lander-hosting`, the optional
parent-only `moonrockz/moon-lander-moonx`, the optional `moonrockz/moon-lander-hubs`,
the optional `moonrockz/moon-lander-plugins`, and the umbrella `moonrockz/moon-lander`.
Each imports only the modules below it (`mise run validate` checks this). The logging module imports only the MoonBit core
library; `runtime` imports only the MoonBit core library: its kernel package never
imports `moonbitlang/core/async`, its root package imports it only outside wasm-gc,
and only mediator, actors and the umbrella import the runtime module;
`logging-hosting-async` imports core, logging and `moonbitlang/core/async`, never
config, mediator or hosting; `actors` imports only core, `moonbitlang/core/async` and
`moonrockz/ion`, with only the `moonrockz/ion/ion` package from Ion; `hubs` imports only
core, logging, actors, hosting and `moonrockz/signalr`, with hosting only in its `hosting`
package, and no other framework module imports it; `plugins` imports only core, logging,
hosting and `moonrockz/extism`, with hosting only in its `hosting` package and Extism only in
its `wasm` package, and no other framework module imports it. The standalone `moonrockz/signalr`
imports no module except the MoonBit core library.
Moonx imports no framework module or canonical async, and no other framework
module imports Moonx. Its `/launch` command is a process adapter, not an
application command model. The module names are provisional.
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
