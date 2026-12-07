# Tasks

Status: owner approved on 2026-12-06 (including DEP-1 and FFI-1). Epic: `lander-9z7`.

## 1. Tracer bullet: four-target session package on moon-lander-runtime

Bead: lander-9z7.1

- [x] 1.1 Update `pkgs/logging-hosting-async/moon.mod`, `scripts/validate-packages.mbtx`, and `CODING_STANDARDS.md` section 7 to allow `moonrockz/moon-lander-logging-hosting-async` to import `moonrockz/moon-lander-runtime`, and verify `mise run validate` passes.
- [x] 1.2 Add `CustomSinkName` (with smart constructor `CustomSinkName::parse` and typed `SettingsError` failure) and `SinkTarget::Custom(CustomSinkName)` to `pkgs/logging-hosting-async`, add unit tests covering valid names, empty/whitespace, NUL, and control characters, and verify `mise run check:logging` passes on all four targets.
- [x] 1.3 Create `pkgs/logging-hosting-async/session` (`Session`, `SessionLogger`, `Destination`, `with_outputs`) backed by `moonrockz/moon-lander-runtime`, re-export `Session` and `SessionLogger` from `pkgs/logging-hosting-async/runtime` without breaking its public API, and verify a tracer session test passes on `wasm`, `wasm-gc` (under `@driver.run_virtual`), `js`, and `native`.

## 2. Full four-target session test parity and docs

Bead: lander-9z7.2

- [x] 2.1 Move the pure session behavior tests into `pkgs/logging-hosting-async/session` (covering single-capture timestamps, queue event/byte/record limits, failure isolation, observer reentrancy, idempotent close, drain barriers, drain timeouts, per-sink `FilterRules`, live `FilterSwitch`, and `CustomSinkName` reports) running via `async test` on `native`/`js`/`wasm` and `@driver.run_virtual` on `wasm-gc`, and verify every test passes on all four targets.
- [x] 2.2 Add `pkgs/logging-hosting-async/session` to `scripts/check-logging.mbtx` requiring a nonzero test count on all four targets, verify `pkgs/logging-hosting-async/session` emits no `moonlander_browser_console` Wasm import, and confirm `scripts/check-logging-sinks.mbtx` still rejects `runtime` imports on `wasm-gc`.
- [x] 2.3 Write `pkgs/logging-hosting-async/session/README.mbt.md`, update `pkgs/logging-hosting-async/README.mbt.md` and `pkgs/logging-hosting-async/runtime/README.mbt.md` with compile-checked examples, commit `pkg.generated.mbti` updates, and verify `mise run lint` and `mise run check:logging` pass.

## 3. Browser console TypeScript adapter and opt-in browser package (`js` and `wasm-gc`)

Bead: lander-9z7.3

- [x] 3.1 Add `pkgs/logging-hosting-async/adapters/browser/` (`index.ts` for `js` `globalThis.console` + `Date.now()` and `wasm_host.ts` exporting `createBrowserConsoleImports` for `moonlander_browser_console`), add the Bun build and freshness check tasks to `.config/mise/tasks/` and `scripts/check.mbtx`, document the narrow browser adapter exception in `CODING_STANDARDS.md` section 8, and verify the freshness check fails when stale and passes when current.
- [x] 3.2 Create `pkgs/logging-hosting-async/browser` (`supported_targets = "js+wasm-gc"`) implementing `BrowserConsoleLogger`, `browser_clock`, and `browser_console_destination` with level mapping (`console.debug`/`info`/`warn`/`error`), plain escaped text without ANSI escapes, structured JS object metadata when properties/context exist, and the scalar `moonlander_browser_console` WasmGC host imports; verify it compiles on `js` and `wasm-gc` and fails with a target diagnostic on `native` and `wasm`.
- [x] 3.3 Add unit tests for level mapping, control-character escaping, structured JSON metadata encoding (including duplicate property handling and empty-property omission), `FilterRules`/`FilterSwitch`, and `include_context` behavior, write `pkgs/logging-hosting-async/browser/README.mbt.md`, and verify `mise run lint` and `mise run check:logging-sinks` pass.

## 4. Real-browser Playwright verification and candidate publication gate

Bead: lander-9z7.4

- [x] 4.1 Add browser logging fixtures (`js` and `wasm-gc` with both a sync export and a `@driver.Pump` session export) and Playwright specs in `tests/browser/` asserting DevTools console types, plain escaped text, Unicode surrogate pairs, structured JS object arguments (`msg.args()[1].jsonValue()`), and `@driver.Pump` drain/report completion, and verify `mise run test:browser` passes on Chromium, Firefox, and WebKit.
- [x] 4.2 Add isolated registry consumers for `moonrockz/moon-lander-logging-hosting-async/session` (4 targets) and `moonrockz/moon-lander-logging-hosting-async/browser` (`js` and `wasm-gc`) to `tests/registry-consumers/` and `scripts/check-framework-registry.mbtx`, and verify `mise run check:framework-registry` passes.
- [x] 4.3 Run the full `Strict` verification gate (`mise run format`, `mise run check`, `mise run test:browser`, and `mise exec -- openspec validate --all --strict`) and verify every check passes with zero warnings.

## Workflow follow-up

- Review the proposal, specs, design, and task groups with the owner and record owner approval of DEP-1 and FFI-1.
- Create one epic and one story bead per task group (`bd`) and record each bead ID on its group's `Bead:` line before starting implementation.
- Archive the change in the final pull request (`mise exec -- openspec archive add-wasm-gc-and-browser-logging --yes`), validate with `mise exec -- openspec validate --all --strict`, and close and sync beads after merge.
