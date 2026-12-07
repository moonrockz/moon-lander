# Proposal: Support wasm-gc logging sessions and browser console logging

## Why

Two gaps stop applications on `wasm-gc` and in web browsers from using Moon-Lander's structured logging delivery:

- `moonrockz/moon-lander-logging-hosting-async/runtime` imports `moonbitlang/core/async` directly and restricts its target list to `native+wasm+js`. Because `moonrockz/moon-lander-runtime` now provides the non-I/O async contract on all four targets, the bounded logging session engine no longer needs to be excluded from `wasm-gc`.
- Neither `js` nor `wasm-gc` browser applications have a built-in console logger. The current `js` adapter imports `node:process` and `node:fs/promises`, so it cannot load in a browser, and browsers support both WasmGC (Chrome 119+, Firefox 120+, Safari 18.2+) and level-aware DevTools consoles (`console.debug`, `console.info`, `console.warn`, `console.error`).

Example: a browser application compiled to `wasm-gc` runs actors and async handlers under `@driver.Pump`, wants bounded log capture with live `FilterSwitch` rules, and wants events written to browser DevTools by severity level with structured properties. Today it must rebuild session queuing, draining, and browser console bridging by hand.

## What Changes

- Allow `moonrockz/moon-lander-logging-hosting-async` to import `moonrockz/moon-lander-runtime`, which sits at the bottom module layer with no framework dependencies.
- Add `CustomSinkName` (with smart constructor and typed `SettingsError` failure) and `SinkTarget::Custom(CustomSinkName)` to the portable root package of `moonrockz/moon-lander-logging-hosting-async`.
- Add a four-target `moonrockz/moon-lander-logging-hosting-async/session` package built on `moonrockz/moon-lander-runtime` that owns the bounded async `Session`, `SessionLogger`, `Destination`, drain barrier, timeout close, failure isolation, and `SessionReport` over caller-supplied async outputs. Each pluggable output receives both the captured `@formatting.LogRecord` and its rendered text, and takes an explicit clock.
- Re-export `Session` and `SessionLogger` from `moonrockz/moon-lander-logging-hosting-async/runtime`, which stays on `native+wasm+js` for OS console streams and rolling files. Importing `runtime` on `wasm-gc` continues to fail at build time with a target diagnostic.
- Add an opt-in `moonrockz/moon-lander-logging-hosting-async/browser` package (`supported_targets = "js+wasm-gc"`) with:
  - A synchronous `BrowserConsoleLogger` (`Logger` implementation) and a `session` destination builder that map Moon-Lander levels to `console.debug`, `console.info`, `console.warn`, and `console.error`, escape control characters without ANSI escapes, and attach structured properties and context as a plain JS object when present.
  - On `js`: a narrow browser TypeScript adapter over `globalThis.console` and `Date.now()` with no `node:*` imports.
  - On `wasm-gc`: a minimal scalar WebAssembly host import contract (`moonlander_browser_console`) plus a small JS import helper (`createBrowserConsoleImports`) for `WebAssembly.instantiate`, requiring no `wasm:js-string` builtins so it runs on Safari 18.2+, Chrome 119+, and Firefox 120+.
- Verify the `browser` package end to end in real browsers (Chromium, Firefox, WebKit) through the existing Playwright harness in `tests/browser/` for both `js` and `wasm-gc` (sync and `@driver.Pump`).

No existing public API breaks on `native`, `wasm`, or `js`.

## Out of scope

- OS file sinks, rolling files, or process standard streams on `wasm-gc`. `wasm-gc` has no core async filesystem or separate `stderr` stream.
- Moving `moonrockz/moon-lander-hosting/logging` to `wasm-gc`. That bridge depends on the console host driver (`native+js`).
- Network log shippers (Loki, OTLP, `fetch` batching) or browser storage sinks (IndexedDB, OPFS). The pluggable `Destination` seam enables applications to build them without adding dependencies here.
- Record processors (redaction, sampling, rate limiting, deduplication) and transient sink circuit-breakers. Those are separate future changes.
- Relying on `wasm:js-string` builtins as a hard requirement for the `wasm-gc` browser console contract.

## Capabilities

### New Capabilities

- `browser-console-logging`: opt-in level-aware browser DevTools console logging for `js` and `wasm-gc`, including the `wasm-gc` host import contract, JS loader helper, structured metadata emission, and real-browser verification.

### Modified Capabilities

- `logging-sinks`: add the four-target `session` package with record-aware pluggable destinations and `SinkTarget::Custom(CustomSinkName)`, backed by `moonrockz/moon-lander-runtime`, while preserving `runtime` target limits (`native+wasm+js`).
- `framework-modules`: permit `moonrockz/moon-lander-logging-hosting-async` to import `moonrockz/moon-lander-runtime`.
- `framework-publication`: extend candidate archive consumer verification for `moonrockz/moon-lander-logging-hosting-async` to cover the four-target `session` package and the `js`/`wasm-gc` `browser` package.

## Tracking

- Create one epic and one story bead for each task group in `tasks.md` after owner approval.

## Impact

- `pkgs/logging-hosting-async`: `moon.mod`, root (`settings.mbt`, `report.mbt`), new `session/` package, refactored `runtime/` package, new `browser/` package, and new `adapters/browser/` TypeScript adapter.
- `scripts/validate-packages.mbtx`, `scripts/check-logging.mbtx`, `scripts/check-logging-sinks.mbtx`, `scripts/build-browser-adapter.mbtx` (or a sibling adapter build/check task), and `scripts/check-framework-registry.mbtx`.
- `tests/browser/` (Playwright tests for `js` and `wasm-gc` browser console output) and `tests/registry-consumers/`.
- `CODING_STANDARDS.md` (sections 7 and 8) and `docs/` / package `README.mbt.md` files.
- Three modified main specs and one new main spec listed above.
