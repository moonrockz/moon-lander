## ADDED Requirements

### Requirement: Portable four-target async logging sessions

The `moonrockz/moon-lander-logging-hosting-async/session` package SHALL build and
test on `wasm`, `wasm-gc`, `js`, and `native`. It SHALL use
`moonrockz/moon-lander-runtime` for task groups, condition variables, cancellation
checks, cancellation protection, and drain time limits, and MUST NOT import
`moonbitlang/core/async`, OS stdio, OS filesystem, Node.js, or browser adapters.

#### Scenario: Session package runs on wasm-gc under virtual time

- **WHEN** a `wasm-gc` sync test runs a logging session through `@driver.run_virtual` with an in-memory output and a 50 ms drain limit
- **THEN** records are captured, drained, timed out, and reported with the same counts and order as on `native`, `js`, and `wasm`, without real-time waiting

#### Scenario: Session package builds on all four targets without OS I/O

- **WHEN** `mise run check:logging` checks `pkgs/logging-hosting-async/session` on `wasm`, `wasm-gc`, `js`, and `native`
- **THEN** every target compiles with zero warnings and runs a nonzero count of session tests

### Requirement: Record-aware pluggable destinations

The `session` package SHALL accept caller-supplied async `Destination` values. Each
destination SHALL carry a `SinkTarget`, a `SinkFilter`, a synchronous renderer for
UTF-8 byte accounting, an async write callback receiving both `@formatting.LogRecord`
and its rendered `String`, and an async close callback. `with_outputs` SHALL require
an explicit `clock` function so targets without a wall clock never stamp Unix epoch
zero silently.

#### Scenario: Custom destination receives structured record and rendered line

- **WHEN** a session runs with a custom destination identified by `CustomSinkName::parse("devtools")`
- **THEN** the destination write callback receives the captured `LogRecord` (level, timestamp, category, properties, context, error text) together with the rendered text, and `SessionReport` identifies the destination as `SinkTarget::Custom`

#### Scenario: Custom destination failure isolates and reports without stopping others

- **WHEN** a custom destination returns a write failure while a second destination stays healthy
- **THEN** the failed destination stops and counts later accepted records as undelivered, the healthy destination continues writing, and `SessionReport` records the typed `SinkFailure` for the custom target

### Requirement: Validated custom sink names

The root package of `moonrockz/moon-lander-logging-hosting-async` SHALL define a
`CustomSinkName` value type with private fields and a smart constructor
`CustomSinkName::parse` that rejects empty names, whitespace-only names, and names
containing NUL or control characters with a typed `SettingsError` case. `SinkTarget`
SHALL include `Custom(CustomSinkName)`.

#### Scenario: Invalid custom sink names fail at parse time

- **WHEN** a caller calls `CustomSinkName::parse` with `""`, `"   "`, or `"bad\nname"`
- **THEN** parsing raises a typed `SettingsError` naming the input and broken rule

#### Scenario: Valid custom sink name formats in reports

- **WHEN** a caller parses `"browser-console"` as a `CustomSinkName` and constructs `SinkTarget::Custom`
- **THEN** the target formats visibly in `SinkFailure::message` and `DestinationReport`

## MODIFIED Requirements

### Requirement: Standalone logging runtime

`moonrockz/moon-lander-logging-hosting-async` SHALL own settings, reports, four-target
`session`, opt-in `browser`, and OS `runtime` sinks without importing configuration or
hosting. Root settings, reports, and `session` MUST build on all four targets.
`hosting/logging` MUST hold only the `native`/`js` host bridge. OS `runtime` MUST
support `native`, `wasm` under Moonrun, and `js`, re-export `Session` and
`SessionLogger`, and MUST NOT build on `wasm-gc`.

#### Scenario: Standalone sinks do not import the application host

- **WHEN** an isolated native or Node/Bun consumer imports the optional logging runtime
- **THEN** it can use console and file sinks without resolving configuration or hosting modules

#### Scenario: Portable settings and explicit runtime target limits

- **WHEN** consumers compile the optional module root and its `session` package on all four targets and attempt to import its OS `runtime` package on `wasm-gc`
- **THEN** settings, report values, and `session` compile on all four targets, while importing `runtime` on `wasm-gc` fails with a target diagnostic instead of providing a silent sink

#### Scenario: A command under Moonrun writes a log file

- **WHEN** a wasm program that Moonrun runs sends an event to a file destination
- **THEN** the file has the same record as the one that the native build of the program writes
