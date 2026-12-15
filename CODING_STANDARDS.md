# Coding Standards

These standards apply to all MoonBit libraries, apps, tests and task scripts in
Moon-Lander. This file is the one reference for how code is modeled, written, tested
and reviewed. [AGENTS.md](AGENTS.md) gives the workflow and points here.

The review checklist that enforces these rules is
[.agents/skills/code-review/SKILL.md](.agents/skills/code-review/SKILL.md). The testing
workflow is [.agents/skills/test-director/SKILL.md](.agents/skills/test-director/SKILL.md).

## 1. Functional core, imperative shell

- Put domain rules, state transitions, parsing and decisions in pure functions. Keep
  I/O, processes, network calls, file systems, clocks and orchestration in a thin shell.
- Give all inputs explicitly, also time, randomness, environment values and platform
  rules. Domain code does not read hidden global or process state.
- Return values, decisions or events from the core. The shell runs them.
- Keep I/O in host adapters and other boundary code. Public state is not mutable.
- Use `moonbitlang/core/async` for process and filesystem operations. Propagate
  failures through nonzero exit codes. The only other I/O is in
  [the approved boundary exceptions](#8-approved-boundary-exceptions).
- Local mutation is permitted in a function body for performance. Keep it inside the
  function. A mutable alias must not escape, and the behavior that a caller sees must
  stay that of the pure API.

## 2. Domain modeling

Do not use primitive obsession. Parse, do not validate. Make invalid states
unrepresentable. These rules come before convenience, and the `code-reviewer` agents
check them first.

### Domain types and smart constructors

- When a value has rules, make a type for it. Do not use a raw `String`, `Int`,
  `Array` or `Map` for it. Examples: names, prefixes, keys, paths, durations, ports
  and exit codes.
- Give each type a smart constructor, for example
  `AppName::parse(text) -> AppName raise NameError`. Keep the fields private, so the
  constructor is the only way to make a value. Do not use a `pub(all)` struct or a
  public tuple struct for a value that has rules.
- Parse one time, at the boundary where the raw value enters. After the parse, pass
  the type, not the raw value. Do not check the same rules again later.
- Do not write an `is_valid_*` or `validate_*` function that gives a `Bool` in place of
  a parse into a type.
- A parse failure is a typed `suberror` that names the input and the rule it breaks.
- When a value is valid by construction, give a constructor that cannot fail, for
  example a constant (`ExitCode::success()`) or a value derived from another valid
  value (a default prefix from an `AppName`).
- Text that has no rules, such as a message body, can stay a `String`. Say so in the
  doc comment when it is not clear.

### Alternatives and order

- Use an enum for a fixed set of cases, not a string or an integer code. Give a case
  its data as a payload, not as optional fields or flags of a flat struct. Match all
  cases.
- When an operation is correct only after another one, give each state its own type
  and expose only the correct transitions. The compiler then checks the order.

### Boundary types and core types

- Keep a wire type or a file type (JSON, TOML, the plugin ABI, a SignalR message)
  apart from the core type when their forms or rules are different. Connect them with
  explicit functions.
- Do not store a value that the code can derive, when the stored copy can disagree
  with its source.

### Extension points

- When a subsystem has replaceable parts, such as sinks, formats, drivers or plugin
  kinds, model the extension point as a trait or as a value that a caller supplies.
  Do not match on a fixed list of names.
- Describe work as values and let one small runtime run them, so a test can run the
  same value with a deterministic runner. Actor receives are the model.

### Immutability

- Public values do not change after construction. A builder step gives a new value
  and leaves the earlier value unchanged.
- Do not expose a mutable `Array` or `Map` that lets a caller break a value after its
  construction. Give a read-only view or a copy.

## 3. MoonBit conventions

- **Errors:** use typed `suberror` values. Never match on the text of an error
  message. Do not call `abort` or `panic` for a fault that an input can cause.
- **Public API:** give each public item a doc comment that agrees with its behavior.
  Commit the `pkg.generated.mbti` file of each package. `mise run lint` writes these
  files and fails when one is new or changed and not staged.
- **Language:** write documentation, comments, specs and commit messages in ASD-STE100
  Simplified Technical English.
- **Targets:** library code builds and tests on `wasm`, `wasm-gc`, `js` and `native`.
  When a new package limits its targets on purpose, give the reason in a comment in
  `moon.pkg`. Add the comment to an older package when you change its targets. Use `options(targets: ...)` or `#cfg` for per-target code.
- **Warnings:** do not add a `warnings` override in `moon.pkg` without a comment that
  gives the reason and when to remove it. Keep an override as narrow as possible.
- **Async:** library, test and fixture packages use `moonbitlang/core/async`, or the
  `moonrockz/moon-lander-runtime` contract that selects it, never the standalone
  `moonbitlang/async` module: its versions after 0.22.5 do not validate on wasm-gc, and
  0.22.5 has its own thread pool that does not link next to the core runtime (bead
  `lander-8vs`). Only `apps/site` keeps the standalone module, at 0.22.11, because
  Telescope needs it. Task scripts use 0.22.11, which shares the core runtime.
- **README examples:** package README examples go in `README.mbt.md` files, so the
  tests compile them.
- **Layout:** put libraries under `pkgs/` and executables under `apps/`. Register
  modules in `moon.work`. Add acceptance suites under the unpublished `tests/` module.
- **Versions:** the root `moon.mod` is the version source of truth. Keep member
  versions and source version strings aligned with `scripts/versions.mbtx`.
- **Formatting:** run `mise run format` before you commit MoonBit code.

## 4. Task scripts

- Pin tools in `.config/mise/config.toml`. Expose automation as mise tasks.
- Prefer a file task: an executable file in `.config/mise/tasks/`, where
  `check/plugin-abi` gives the task `check:plugin-abi` and `#MISE` comments hold the
  description and the dependencies. A `[tasks]` entry in `.config/mise/config.toml` is
  the last choice. Do not add one when a file task can do the work.
- Prefer MoonBit for the logic (`scripts/*.mbtx`, run with `moonx`, with pinned
  imports), then Python, then shell. A task that only calls one tool, such as
  `zig build`, calls it directly.
- `moonx` rejects a shebang line, so a `.mbtx` file cannot be a file task itself: its
  file task is a short shell file that runs
  `exec moonx scripts/toolchain.mbtx scripts/<name>.mbtx "$@"`.
- Run tasks through mise, or run a script directly as
  `moonx scripts/toolchain.mbtx scripts/<name>.mbtx`. Each MoonBit task bootstraps with
  `moonx` from PATH, so the global toolchain must accept the frontmatter import syntax;
  the wrapper puts the pin first for every nested call.
- A new script parses its arguments one time into types, and an argument that it
  does not know is a usage error. Some older scripts ignore an unknown argument;
  correct one when you change its arguments.
- Give a new script tests, in the script or in `scripts/features/<stem>.feature`.
  `moon test` of a package does not include `.mbtx` files, so `mise run test:scripts`
  is their only test runner. Run it after a change of a script.
- Benchmarks are local tools. Run them through a manual mise task, never in
  `mise run check`, CI or the release workflow.

## 5. Testing style

Prefer designs that are naturally testable. A unit test should check behavior
through public values, without real time, real I/O or a running event loop where
possible.

- **Unit tests:** keep unit and regression tests beside each package. Test each rule
  of a smart constructor with values on each side of the limit.
- **Time and order:** give time, randomness and I/O as explicit inputs or host
  adapters. In async tests, use acknowledgements for ordering. Use a sleep only for a
  real deadline test. A test on a real host clock allows the rounding of that clock:
  a timer can end 1 ms early on a clock of whole milliseconds.
- **Design choice:** when two designs are otherwise equal, choose the one that a test
  can check without a scope, a task group or a host.
- **Assertions:** a package that imports `moonrockz/expect` groups independent
  assertions with `expect_all`, so one failure does not hide the other ones. Keep a
  check outside the group when later checks need its value.
- **Laws:** give domain types, codecs and parsers property tests, beside the package
  or under `tests/<area>-laws/` when the area has that suite. A generator makes
  valid inputs by construction, a shrinker keeps them valid, and each property
  declares its seed, case count and size limits.
- **Acceptance:** put the scenarios of a spec under `tests/<area>-acceptance/`, with
  `moonrockz/moonspec` where the suite uses Gherkin. Use public APIs only, and keep
  scenario state in the `World` of the scenario.
- **Conformance:** when two engines or two transports must agree, write one scenario
  list and run it with each harness, as `tests/runtime-conformance` and
  `tests/plugins-conformance` do.
- **Zero tests is a failure:** a target leg that runs no test does not count as a
  pass. `check:runtime`, `check:mediator`, `check:actors`, `check:eventing`,
  `check:logging` and `check:sigstore` check this for their areas.
- **A flaky test is a bug.** Make a bead for it and correct the test or the code. Do
  not only run the job again.
- **Modes and commands:** follow
  [.agents/skills/test-director/SKILL.md](.agents/skills/test-director/SKILL.md).

## 6. Cross-platform rules

The libraries run on Linux, macOS and Windows. Most CI jobs run only on Linux, so a
fault of one system does not show there.

- **A platform is a value.** Write a rule that is different on each system as a pure
  function that takes the platform as an input, and test each case on each machine.
  Only the shell reads the platform of the machine.
- **A generated file is the same on each system.** It has `/` in each path, LF line
  ends and no path of the machine. Each generator has a check task that rejects a
  stale file without a write, for example `check:plugin-abi` for `build:plugin-abi`.
- **Verify a capability. Do not assume it from its presence.** Look at the result of
  the operation, and report a wrong result as a typed error.
- **An external tool reads no settings of the machine.** A test that starts a tool
  gives it the settings of the test, with isolated caches and no user configuration.
- **A skip has a name and a reason.** A test that cannot run on one system says which
  system can run it. A skip must not hide a fault of the code.
- **A cross-built program is not proof of runtime behavior.** `moonbitlang/core/async`
  does not cross-build to macOS or Windows, so hosting and the config host keep their
  native macOS and Windows CI legs.
- **zig-cross.** Consult `zig-cross` doctor before you change the zig-cross pin,
  `ZIG_CROSS_RUNTIME`, `programs` in `scripts/cross-build.mbtx` or a cross-build CI
  job: `mise run doctor:zig-cross` (add `-- --json` for the `schema_version: 1`
  report), on each host OS that the change affects. Use the finding codes and
  `next_steps`, check them against the real programs, and record them in the pull
  request. See "Cross-builds with zig-cross" in `README.md`. Consume `zig-cross`
  through `moonx`; do not vendor it.
- **Run the checks on your system.** When a change touches a driver, a script, a
  generator or a test harness, run its checks on your system before you push, and say
  in the pull request which systems you ran.

## 7. Module boundaries

The framework is thirteen modules: `moonrockz/moon-lander-core`,
`moonrockz/moon-lander-logging`, `moonrockz/moon-lander-runtime`,
`moonrockz/moon-lander-config`, `moonrockz/moon-lander-mediator`,
the optional `moonrockz/moon-lander-logging-hosting-async`, the optional
`moonrockz/moon-lander-actors`, `moonrockz/moon-lander-hosting`, the optional
parent-only `moonrockz/moon-lander-moonx`, the optional `moonrockz/moon-lander-hubs`,
the optional `moonrockz/moon-lander-plugins`, the optional
`moonrockz/moon-lander-eventing`, and the umbrella `moonrockz/moon-lander`.
Each imports only the modules below it (`mise run validate` checks this). The module
names are provisional.

- `logging` imports only the MoonBit core library.
- `runtime` imports only the MoonBit core library: its kernel package never imports
  `moonbitlang/core/async`, its root package imports it only outside wasm-gc, and only
  mediator, logging-hosting-async, actors, eventing and the umbrella import the runtime module.
- `logging-hosting-async` imports core, logging, runtime and `moonbitlang/core/async`,
  never config, mediator or hosting.
- `actors` imports only core, `moonbitlang/core/async` and `moonrockz/ion`, with only
  the `moonrockz/ion/ion` package from Ion.
- `hubs` imports only core, logging, actors, hosting and `moonrockz/signalr`, with
  hosting only in its `hosting` package, and no other framework module imports it.
- `plugins` imports only core, logging, hosting and `moonrockz/extism`, with hosting
  only in its `hosting` package and Extism only in its `wasm` package, and no other
  framework module imports it.
- `eventing` imports only core, logging, runtime, mediator, actors, hosting and
  `moonrockz/eventing`, with mediator only in its `mediator` package, actors only in
  its `actors` package, and hosting and runtime only in its `hosting` package, and no
  other framework module imports it.
- The standalone `moonrockz/signalr` imports no module except the MoonBit core library.
- Moonx imports no framework module or canonical async, and no other framework module
  imports Moonx. Its `/launch` command is a process adapter, not an application
  command model.
- Do not add UI packages or a separate regolith module. One exception: the unpublished
  docs tool `apps/site` can use Rabbita. No other module can import it, and the
  published library stays UI-free. Moonbase owns its UI and desktop shell.

## 8. Approved boundary exceptions

Each exception below has a narrow scope. Do not add an exception without the owner.
Do not use one for work that its paragraph does not name.

### TypeScript adapters

- **Config host.** js file access in `moonrockz/moon-lander-config/host` uses the
  TypeScript adapter over `node:fs` in `pkgs/config/adapters/node/`, built with Bun
  through `scripts/build-node-adapter.mbtx`. Its test fixtures use a separate
  TypeScript entry point and generated test file.
- **Hosting.** The js standard-error write of the hosting error report and the js
  signal listeners of `moonrockz/moon-lander-hosting/console` use a TypeScript adapter
  over `node:*` in `pkgs/hosting/adapters/node/`, with the same rules, built by the
  same script as a second entry point.
- **Logging runtime.** The js console streams and log files of
  `moonrockz/moon-lander-logging-hosting-async/runtime` use a TypeScript adapter over
  `node:process` and `node:fs/promises` in `pkgs/logging-hosting-async/adapters/node/`,
  with the same rules and the same script. It covers only stream writes and the
  terminal check, `mkdir`, exclusive create, append, write, close, `readdir`, `lstat`
  and `unlink`, because `moonbitlang/core/async` has no js `fs` or `stdio`; native and
  wasm use `moonbitlang/core/async`. Do not use it for other Node.js I/O.
- **Browser logging.** The opt-in browser console package
  `moonrockz/moon-lander-logging-hosting-async/browser` (`js` and `wasm-gc`) uses a
  TypeScript adapter in `pkgs/logging-hosting-async/adapters/browser/`, bundled with
  Bun through `scripts/build-browser-logging-adapter.mbtx`. It uses only
  `globalThis.console` and `Date.now()`, imports no `node:*` module and no DOM API,
  and provides both the inline `js` FFI (`browser.generated.js.mbt`) and the
  zero-dependency `wasm-gc` host import helper (`wasm_host.generated.mjs`) for
  `moonlander_browser_console`. `mise run check:browser-logging-adapter` rejects
  stale files.
- **SignalR client.** The js WebSocket of `moonrockz/signalr/client` uses a TypeScript
  adapter in `pkgs/signalr/adapters/websocket/`, because
  `moonbitlang/core/async/websocket` has no js client. It uses only the global
  `WebSocket` of browsers, Node.js and Bun, imports nothing, and covers only open,
  send, receive and close. `scripts/build-websocket-adapter.mbtx` bundles it with Bun;
  `mise run check:websocket-adapter` rejects a stale bundle. Use
  `moonbitlang/core/async/http` for all HTTP requests of the client.
- **Browser.** Browser Web API calls may use TypeScript in
  `pkgs/config/adapters/browser/`, bundled with the pinned Bun browser target through
  moonx. The unpublished feasibility fixture and Playwright tests live under `tests/`;
  HTTP serving, installation, build and process lifecycle stay in MoonBit task
  scripts. No published package may contain selection UI or a Node browser shim.

### C stubs

- **Application credential storage.** The native adapter in
  `pkgs/config/credentials/credential_store.c` can check, read, save and remove
  an exact application-owned entry through Windows Credential Manager, macOS
  Keychain or Linux Secret Service. It cannot enumerate entries, change store
  settings or use a file fallback. The application owns the decision to save.
- **Console signals.** Native signal handlers in `pkgs/hosting/console` use a C stub
  (`signal_stub.c`, a `native-stub`), because `moonbitlang/core/async` gives no
  SIGQUIT, no signal identity and no handler that runs during code that never yields.
  The stub does only async-signal-safe work. All other process and filesystem work
  stays with `moonbitlang/core/async`.
- **Plugin transport.** The native plugin transport uses a C stub
  (`pkgs/plugins/abi/abi_stub.c`, a `native-stub`), because a MoonBit function cannot
  be a C function pointer in a table and a plugin thread cannot call into MoonBit. The
  owner approved it (design ABI-5). It only calls the function pointers of the service
  table, holds the host table with the allocator, the log buffer and the atomic wake
  flag, and copies bytes. No MoonBit object crosses to the plugin, and it does no
  process or file work.
- **Plugin worker.** A worker program of `moonrockz/moon-lander-plugins/worker` uses a
  C stub (`pkgs/plugins/worker/signal_stub.c`, a `native-stub`) that makes the process
  ignore SIGINT and SIGTERM, and on Windows the console events Ctrl-C and Ctrl-Break,
  because core async can select its cancellation signals but cannot ignore a signal.
  The owner approved it (design ABI-5, WRK-4). `serve` installs it first and then
  clears the cancellation signals of core async. The stub does no other work. The host
  side, `moonrockz/moon-lander-plugins/process`, starts and ends workers with core
  `@process` only.
- **Windows console controller.** The unpublished Windows console controller under
  `tests/moonx-console-controller` uses C only for isolated console creation and
  control unavailable in public spawn flags; async owns I/O and waits.

### Zig

- The native plugin ABI of `moonrockz/moon-lander-plugins/abi` has one source,
  `abi.zig`, in the Zig package `pkgs/plugins/abi/`, the only Zig source of the
  published library. Change the ABI only there, then run `mise run build:plugin-abi`,
  which writes `moonlander_plugin.h` and `abi_layout.generated.mbt`;
  `mise run check:plugin-abi` rejects a stale file. Keep the package's `build.zig.zon`
  version equal to the shared version (`scripts/versions.mbtx`). Its minimum Zig
  version has one source, `build.zig.zon`, which `build.zig` reads; keep the Zig pin
  at or above it. An application never needs Zig. Zig test plugins live in
  `tests/plugins-native/zig/`, outside the MoonBit workspace; run
  `mise run check:plugins` after a change of `pkgs/plugins/abi`.

### C#

- The C# programs in `tests/signalr-dotnet` are private fixtures of the SignalR
  compatibility suite. They never publish, and no other C# code may enter the
  repository. mise pins their SDKs, `global.json` names the first one, and their
  packages are exact pins with lock files. Keep their hub and scenarios equal to
  `tests/signalr-contract` and `tests/signalr-scenarios`. The drivers for
  `@microsoft/signalr` are in `tests/signalr-js`. `scripts/check-signalr.mbtx` owns all
  process lifecycle; run `mise run check:signalr` after a change of `pkgs/signalr` or
  `pkgs/hubs`.

### Moonx

- **Frozen runtime.** The optional parent-only `moonrockz/moon-lander-moonx` driver
  uses the frozen, namespaced async 0.22.5 subset in `pkgs/moonx/runtime/`. This
  owner-approved compatibility boundary supplies original-signal observation on stock
  Moonx; it must never share an executable with canonical async. Its generated native
  stubs and Wasm ABI are upstream source, not a custom toolchain. Regenerate and
  verify it with `scripts/moonx-runtime.mbtx`; review its declared patches and
  provenance, and retain upstream types inside the frozen subtree. New facade and
  driver code follows all domain and I/O boundary rules. Run retained native and Wasm
  suites sequentially because upstream tests use shared `/tmp` fixture names. See
  `pkgs/moonx/RUNTIME.md` for licensing and the return path.
- **Launcher.** The optional module's thin `pkgs/moonx/launch` executable is an
  owner-approved placement exception for public stock Moonx artifact qualification. It
  calls the public driver, preserves opaque child argv and streams, and owns only
  command help and usage and not-started reporting. It must not copy process lifetime
  logic or application result schemas.

## 9. Enforcement

Review each change against this file and [AGENTS.md](AGENTS.md) before you open a
pull request, with the one checklist in
[.agents/skills/code-review/SKILL.md](.agents/skills/code-review/SKILL.md).
