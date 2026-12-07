# browser-console-logging Specification

## Purpose

Let browser applications on `js` and `wasm-gc` write structured Moon-Lander log
events to browser DevTools consoles (`console.debug`, `console.info`, `console.warn`,
`console.error`) without importing Node.js modules or adding host imports to
non-browser WebAssembly binaries.

```text
target    direct sync logger               async session destination
js        globalThis.console.*             session.with_outputs + globalThis.console.*
wasm-gc   moonlander_browser_console FFI   session.with_outputs (Pump) + moonlander_browser_console FFI
native    not available (build fails)      use logging-hosting-async/runtime
wasm      not available (build fails)      use logging-hosting-async/runtime (Moonrun)
```

## ADDED Requirements

### Requirement: Opt-in browser console package

The optional `moonrockz/moon-lander-logging-hosting-async/browser` package SHALL
support only `js` and `wasm-gc`. Its `js` implementation MUST NOT import `node:*`
modules. Importing the package on `native` or `wasm` MUST fail at build time with a
target diagnostic. A WebAssembly binary that does not import the `browser` package
MUST NOT acquire any `moonlander_browser_console` WebAssembly import.

#### Scenario: Browser package compiles only on js and wasm-gc

- **WHEN** a consumer builds `moonrockz/moon-lander-logging-hosting-async/browser` on `js` and `wasm-gc`
- **THEN** both builds succeed with no `node:*` imports, and building the same import on `native` or `wasm` fails with a target diagnostic

#### Scenario: Non-browser wasm-gc module stays import-free

- **WHEN** a `wasm-gc` program imports `moonrockz/moon-lander-logging-hosting-async/session` without importing `browser`
- **THEN** the compiled `.wasm` import section contains no `moonlander_browser_console` import

### Requirement: Level-mapped DevTools console output

The browser console logger and session destination SHALL map Moon-Lander log levels
to browser `console` methods: `Trace` and `Debug` to `console.debug`, `Information`
to `console.info`, `Warning` to `console.warn`, and `Error` and `Critical` to
`console.error`. Rendered text MUST escape control characters, MUST NOT emit raw
ANSI escape sequences, and MUST include the captured UTC timestamp, level code,
optional category, rendered message, and optional error text.

#### Scenario: Each level calls the matching DevTools method

- **WHEN** a browser program logs one event at each of the six levels (`Trace`, `Debug`, `Information`, `Warning`, `Error`, `Critical`)
- **THEN** DevTools receives `debug`, `debug`, `info`, `warning`, `error`, and `error` console entries in order, each with plain escaped text and no ANSI escape sequences

#### Scenario: Control characters in properties are escaped

- **WHEN** a browser program logs a string property that contains ESC (`\u{1b}[2J`) and carriage return (`\r`)
- **THEN** the console line shows escaped control text and emits no raw ESC or CR character

### Requirement: Structured metadata payload

When an event has template-bound properties, or context properties with context
output enabled, the browser console adapter SHALL pass a plain JavaScript object of
structured metadata as the second argument to `console.<method>(text, data)`,
preserving JSON value types (strings, numbers, booleans, nulls, arrays, objects).
When an event has no emitted structured properties, the adapter SHALL call
`console.<method>(text)` with one argument.

#### Scenario: Properties arrive as an inspectable JS object

- **WHEN** a browser program logs `"Loaded {Count} files from {Path}"` with `[3, "src"]`
- **THEN** `console.info` receives the formatted text as its first argument and a JS object containing `Count: 3` and `Path: "src"` as its second argument

#### Scenario: Event without properties passes one argument

- **WHEN** a browser program logs `"Ready"` with no arguments and no context
- **THEN** `console.info` receives only the formatted text argument

### Requirement: Direct synchronous logger and session integration

The `browser` package SHALL provide a synchronous `BrowserConsoleLogger`
implementing `@logging.Logger` with optional `FilterRules` or `FilterSwitch` and an
explicit `clock` (defaulting to `browser_clock`), usable without an async driver. It
SHALL also provide `browser_console_destination` for `session.with_outputs` with
bounded queuing, drain barriers, and `SessionReport` accounting on `js` and
`wasm-gc`.

#### Scenario: Sync logger works on wasm-gc without a runtime driver

- **WHEN** a `wasm-gc` browser module logs through `BrowserConsoleLogger` inside a synchronous exported function
- **THEN** the event reaches `console.info` immediately without starting `@driver.Pump`

#### Scenario: Session destination drains under Pump on wasm-gc

- **WHEN** a `wasm-gc` browser module runs `session.with_outputs` with `browser_console_destination` under `@driver.Pump`, logs two events, and closes the session
- **THEN** the host pump drives the writer task to completion, DevTools receives both events in order, and `SessionReport` records two written events and zero failures

### Requirement: Scalar wasm-gc host import contract and JS helper

On `wasm-gc`, the `browser` package SHALL use the WebAssembly import module
`moonlander_browser_console` with only scalar `i32` and `i64` types, requiring no
`wasm:js-string` builtins or linear memory. `pkgs/logging-hosting-async/adapters/browser/`
SHALL export a zero-dependency `createBrowserConsoleImports` helper for
`WebAssembly.instantiate` with an optional console override. Generated adapter files
MUST pass a freshness check in `mise run check`.

#### Scenario: WasmGC module loads without js-string builtins

- **WHEN** a browser instantiates a compiled `wasm-gc` module with `WebAssembly.instantiate(bytes, createBrowserConsoleImports())` and no `{ builtins: ["js-string"] }` option
- **THEN** instantiation succeeds and logged events, including non-ASCII Unicode text and structured properties, arrive intact at `console`

#### Scenario: Stale generated browser logging adapter fails checks

- **WHEN** `pkgs/logging-hosting-async/adapters/browser/index.ts` changes without rebuilding the generated adapter files
- **THEN** the browser logging adapter freshness check fails

### Requirement: Real-browser verification across Chromium, Firefox, and WebKit

The browser test suite in `tests/browser/` SHALL verify `js` and `wasm-gc` browser
console logging end to end in real browsers (Chromium and Firefox in pull-request
checks; Chromium, Firefox, and WebKit in full browser runs), checking console entry
types, formatted text, escaped control characters, structured object properties,
synchronous logging, and `@driver.Pump` session draining.

#### Scenario: Playwright verifies js and wasm-gc browser console logging

- **WHEN** `mise run test:browser` runs the browser logging specs
- **THEN** both the `js` and `wasm-gc` browser fixtures emit the expected level-typed DevTools console messages and structured objects on every configured browser engine
