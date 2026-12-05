# Tasks: Add service plugins

Status: approved by the owner on 2026-12-04. Epic `lander-4db`. Each group lands its own
tests and documentation. Group 2 starts only after the spike results are in design.html.
Groups 3 and 4 need group 2 and can run at the same time. Group 5 needs groups 3 and 4.

## 1. Spike

Bead: lander-4db.1

- [x] 1.1 Build the heartbeat service as a MoonBit wasm module with Extism imports, and run its five operations in `moonrockz/extism@0.3.0` on native and js; record the imports, the size, the needed engine features and the result in design.html (WASM-1, WASM-2)
- [x] 1.2 Build the heartbeat service in Zig as a static library, link it into a MoonBit native executable and call its table through a C stub on Linux, macOS and Windows; record the link flags and the result for each platform in design.html (ABI-2, ABI-3)
- [x] 1.3 Run the Zig service in a worker process with core `@process`; record in design.html that a kill ends a stuck call, that the worker ignores Ctrl-C and SIGTERM, that it ends when its standard input closes, and which environment variables Windows needs (WRK-3, WRK-4)
- [x] 1.4 Write a minimal generator that makes a C header and MoonBit constants from one Zig struct; verify on Linux, macOS and Windows that the output is the same and that a C compiler accepts the layout assertions (ABI-1)
- [x] 1.5 When a result changes the plan, update the specs and the tasks of the later groups, and ask the owner before group 2 starts; verify `mise exec -- openspec validate --all --strict`

## 2. Contract, session and MoonBit plugins

Bead: lander-4db.2

- [ ] 2.1 Add the module `moonrockz/moon-lander-plugins` in `pkgs/plugins` to `moon.work`, the version script, the package validation and the publication lists, with the dependency rules of the `framework-modules` delta; verify each scenario of that delta with `mise run validate` and `mise run test:scripts`
- [ ] 2.2 Add the domain types and the message codec in the root package (PLG-2, PLG-3); verify each rule with values on each side of its limit, and the byte layout with fixed vectors, on the four targets
- [ ] 2.3 Add the pure session (PLG-1, PLG-3, PLG-5); verify the scenarios of "Description before start", "One call at a time", "The plugin asks for its next tick", "Finished plugin", "Events and replies" and "Contract rules without a host" with explicit time on the four targets
- [ ] 2.4 Add the MoonBit service value, the `Transport` trait and the conformance suite with the heartbeat scenarios (QUAL-1); verify that the MoonBit transport passes the suite on the four targets
- [ ] 2.5 Add the `hosting` package with `with_plugins`, `plugin_service` and `RunningPlugin` (HOST-1, HOST-2); verify the scenarios of "Plugin as a hosted service", "Settings from configuration", "Failed plugin start", "Plugin failure after start", "Plugin logs", and "Limit that cannot be enforced" of "Call limit", on native, js and wasm
- [ ] 2.6 Write the module guide with the contract, the order, the failure rules and a compiled MoonBit example; verify `mise run validate:guides` and `mise run build:site`

## 3. Wasm plugins

Bead: lander-4db.3

- [ ] 3.1 Add the `wasm` package with the Extism transport, the export and import checks, the memory limit, the policies and the WASI sandbox (WASM-1); verify the scenarios of "Wasm plugin module", "No authority by default" and "Wasm limits" on native and js, and "Enforced limit" of "Call limit" on native
- [ ] 3.2 Add the `guest` package for MoonBit guests (WASM-2); verify the scenario of "Wasm guests written in MoonBit" with a check that reads the import section of the module
- [ ] 3.3 Run the conformance suite with the MoonBit guest on native and js; verify the scenarios of "Supported hosts", with a failed build for wasm-gc
- [ ] 3.4 Document wasm plugins: the exports, the default authority, the limits for each host and the MoonBit guest steps; verify that the guide example compiles and that its module passes the conformance suite

## 4. Native plugin ABI

Bead: lander-4db.4

- [ ] 4.1 Add the Zig package with `abi.zig`, `build.zig`, `build.zig.zon`, the generator, the generated header and constants (ABI-1), keep its version equal to the shared version with `scripts/versions.mbtx`, and add the tasks `build:plugin-abi` and `check:plugin-abi` that run its steps; ask the owner before this task if the tasks can call `zig build` directly; add the Zig rule to `AGENTS.md`; verify the scenarios of "Zig is the source of the ABI" on Linux, macOS and Windows
- [ ] 4.2 Add the C stub and the native transport with the table parse, the allocator, the log buffer and the wake flag (ABI-2, ABI-4); add the stub exception that the owner approved to `AGENTS.md` (ABI-5); verify the scenarios of "Versioned tables", "Memory ownership" and "Wake request from a native thread"
- [ ] 4.3 Add the build helper `addPlugin` (ABI-3), the heartbeat fixture in Zig, built with that helper, and in C, and fixtures for a wrong version, a small table and a missing function; verify that both heartbeat fixtures pass the conformance suite and that each wrong table is refused before a service function runs; verify the scenarios of "Zig build package" and "No Zig for applications", with the C fixture built on a machine with no Zig
- [ ] 4.4 Link two native plugins into one host; verify the scenario of "Build-time linking", and a failed build for js in "Native targets"
- [ ] 4.5 Write the native plugin guide with the three trust statements first, the ownership and thread rules, the build helper and the link flags for each system (ABI-3), and the Zig and C examples; verify the scenario of "Trusted code in the host process", and that CI builds both examples

## 5. Worker processes

Bead: lander-4db.5

- [ ] 5.1 Add the frame codec with its limits (WRK-2); verify the scenarios of "Worker messages" with fixed vectors and no process
- [ ] 5.2 Add the `worker` package with the serve loop and the signal stub, which `serve` installs first; add the stub exception that the owner approved to `AGENTS.md` (ABI-5); verify the scenarios of "Console signals belong to the host" and "Worker ends with its host"
- [ ] 5.3 Add the `process` package with the start, the environment (always with `SystemRoot` on Windows, WRK-4), the standard error lines, the call limit and the stop (WRK-1, WRK-3); verify the scenarios of "Worker placement", "Host stays responsive", "Enforced call limit in a worker", "Worker standard error", "Worker environment" and "Worker stop"
- [ ] 5.4 Run the conformance suite in a worker for the MoonBit, wasm and native kinds, and add the crash fixture; verify the scenarios of "Host survives a worker crash", and both scenarios of "One contract for every plugin kind"
- [ ] 5.5 Add `mise run check:plugins` with the process scenarios, and its CI job on Linux, macOS and Windows; verify that `ci-ok` depends on it and that a deliberate fixture failure makes it fail
- [ ] 5.6 Document workers: the worker program, a worker mode of the own program, the limits, standard output, processes that a worker starts, and that a worker is not a sandbox; verify that the guide example is the program that `check:plugins` runs

## 6. Integration

Bead: lander-4db.6

- [ ] 6.1 Add the plugin consumers to the candidate and published registry checks; verify the scenario "Plugins candidate consumer" of the `framework-publication` delta with `mise run check:framework-registry`
- [ ] 6.2 Run one host with a MoonBit, a wasm, a linked native and a worker plugin at the same time; verify the start order, the stop order and the exit code after a SIGTERM
- [ ] 6.3 Run `mise run format`, `mise run check`, `mise run check:plugins`, `mise run test:native-zig` and `mise exec -- openspec validate --all --strict`; verify that all pass

## Workflow follow-up

- Follow AGENTS.md and CONTRIBUTING.md: the pull request of the last group archives the change; after the merge, close the beads with the PR and merge SHA, close the epic, and sync.
- Make a beads issue for each later change that the owner wants: run-time loading of native libraries, workers on js and Moonrun hosts, and process-tree ownership after `moonbitlang/async#648`.
- Ask the owner before a release.
