# Strict mode (default)

`Strict` is the verification standard of Moon-Lander. Use it for each production
change, each pull request and each release.

All rules in `.agents/skills/test-director/references/non-negotiables.md` apply.

## Test layers

### 1. Unit tests and limit tests

- Keep unit and regression tests beside each package. In `pkgs/`, use `*_test.mbt`
  for the public API and `*_wbtest.mbt` only when a test must see internals. The
  suites under `tests/` use `*_wbtest.mbt` files.
- Test each rule of a smart constructor with values on each side of the limit.
- When a law test or a report finds a bug, keep a regression test for its case.
- Package README examples are in `README.mbt.md`, and `moon test` compiles them.

### 2. Laws

- Add or update property tests for domain types, codecs and parsers. They are beside
  the package, or under `tests/<area>-laws/` when the area has that suite
  (`tests/nbformat-laws`, `tests/notebooks-laws`, `tests/config-conventions-laws`).
- A generator makes valid inputs by construction. A shrinker keeps them valid. Each
  property declares its seed, case count, size and shrink limits.
- The law packages run on `wasm`, `wasm-gc`, `js` and `native`.

### 3. Acceptance (`tests/<area>-acceptance/`)

- Each scenario of a spec has a test. Name the scenario in the test.
- Use public APIs only. Keep the state in the scenario.
- A Gherkin suite uses `moonrockz/moonspec`. On wasm and wasm-gc there is no file
  system, so the feature text is in the test file, and wasm-gc uses the synchronous
  runner.

### 4. Conformance

- When two engines or two transports must agree, one scenario list runs through each
  harness: `tests/runtime-conformance` (core engine and kernel engine),
  `tests/plugins-conformance` (each plugin kind and transport).
- A new behavior of one engine needs its scenario in the shared list.

### 5. Area checks (`check:<area>`)

- Five areas have a task that runs their test paths on each target and fails a leg
  with zero tests: `check:runtime`, `check:mediator`, `check:actors`,
  `check:logging` and `check:sigstore`. Run it after a change of the area.
- An area without such a task has no automatic check. Run its packages and suites
  on each of their targets, and read the test count of each run: zero is a failure.
- See the capability table in `focused-mode.md`.

### 6. Process, browser and registry checks

- Programs that start children, read signals, run in a browser or use a registry
  have their own tasks. `mise run check` runs some of them. The table below names the
  ones that it does not run.

### 7. Task scripts and OpenSpec

- Run `mise run test:scripts` after a change of `scripts/*.mbtx` or
  `scripts/features/*.feature`.
- Run `mise exec -- openspec validate --all --strict` after a change in `openspec/`.

## The gate before a push

Run these and pass them before you push to a pull request, merge, or tick a task in
`openspec/changes/<name>/tasks.md`:

1. Regenerate each generated file that the change affects. Each `build:<name>` task
   has a `check:<name>` task that rejects a stale file:
   `build:node-adapter`, `build:websocket-adapter`, `build:browser-adapter`,
   `build:browser-fixture`, `build:plugin-guests`, `build:plugin-abi`,
   `build:openrpc-artifacts`, `build:openrpc-unicode`, `build:sigstore-assets`.
   The frozen Moonx runtime has `moonx-runtime:generate` and `check:moonx-runtime`.
2. Format: `mise run format`.
3. Lint and validate: `mise run lint`, `mise run validate`. Stage the
   `pkg.generated.mbti` files that lint writes.
4. The full gate: `mise run check`.
5. The checks of the changed area that `mise run check` does not run (table below).
6. Review the diff against `.agents/skills/code-review/SKILL.md`.

The pre-commit hook runs `mise run lint:moonbit -- --staged`. The pre-push hook runs
`mise run lint`, `mise run validate` and `mise run test`. The hooks are a floor, not
the gate.

## What `mise run check` runs

In this order: `check:node-adapter`, `check:websocket-adapter`,
`check:browser-adapter`, `check:browser-fixture`, `check:plugin-guests`,
`check:plugin-abi`, `check:moonx-runtime`, `check:moonx-drift`, `lint`, `validate`,
`test`, `check:authorization`, `check:runtime`, `check:mediator`, `check:actors`,
`check:eventing`, `check:logging`,
`check:sigstore`, `check:logging-sinks`, `check:embedded`, `check:moonx`,
`check:moonx-retained`, `check:config`, `check:formats`, `check:formats-registry`,
`check:openrpc-assets`, `check:openrpc-artifacts`, `check:openrpc-unicode`,
`check:sigstore-assets`, `check:openrpc`, `qualify:openrpc`,
`check:openrpc-registry`, `check:framework-registry`, `test:scripts`, `build`,
`test:browser`.

`scripts/check.mbtx` holds this list. It stops at the first failure.

`test:browser` needs the browser engines. Install them one time with
`mise run browsers:install` (add `-- --with-deps` on Linux). When you cannot install
them, say in the report that `test:browser` did not run on your system.

Pull request CI does not run the full list. No job of `ci.yml` runs `check:runtime`
or `check:websocket-adapter`, and its browser job runs `test:browser-zig` with
Chromium and Firefox only. WebKit runs each night and in the Release workflow. Thus
a local `mise run check` is the only proof of these three before a merge (bead
`lander-3th`).

The Release workflow runs `mise run check` again on `main` before it publishes. A
check that only this run does can fail a release after the merge, so run the full
gate before a release pull request.

## What `mise run check` does not run

Run the task when the change touches its area:

| Task | Run it after a change of | CI runs it on |
| --- | --- | --- |
| `mise run check:console` | `pkgs/hosting/console`, its C stub or its Node adapter | Linux, macOS, Windows |
| `mise run check:moonrun-host` | `pkgs/hosting/moonrun` or the embedded driver | Linux, macOS |
| `mise run test:node-adapter` | A TypeScript adapter in `pkgs/*/adapters/node/` | Linux (Bun), macOS, Windows (Bun) |
| `mise run check:plugins` | `pkgs/plugins/abi`, the worker or the Zig test plugins | Linux, macOS, Windows |
| `mise run check:signalr` | `pkgs/signalr` or `pkgs/hubs` | Linux, macOS |
| `mise run check:signalr-smoke` | The SignalR server or the js client | Linux, macOS |
| `mise run test:native-zig`, `mise run build:cross` | Native toolchain integration, the zig-cross pin or `scripts/cross-build.mbtx` | Linux |
| `mise run test:browser-zig -- --verify-failures` | The browser adapter, the fixture or the parity reference | Linux: Chromium and Firefox on each pull request, WebKit also each night |
| `mise run build:site`, `mise run check:site`, `mise run test:site` | `apps/site`, `docs/` or the site scripts | Linux |

A change of one of these areas is not verified until its CI job passes on each
system of the job. Say in the pull request which of these tasks you ran, and on
which system.

## Not in the gate

- Benchmarks (`mise run bench:<name>`) are manual tools.
- `check:framework-published`, `check:formats-published`, `check:openrpc-published`
  and `check:moonx-published` are release gates. Only the Release workflow runs them.
