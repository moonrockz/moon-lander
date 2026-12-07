# logging-sinks Specification

## Purpose
Let host applications send structured events to a readable console and retained
text or JSON Lines files, with bounded delivery and explicit shutdown results.

## Requirements

### Requirement: Portable formatting and host-only I/O

Formatting and rolling decisions SHALL be pure and testable on wasm, wasm-gc,
js, and native. The logging root MUST retain its existing interface guarantees
and core-only dependencies. Console and filesystem I/O MUST stay in explicit
host adapters supported on native, on wasm under Moonrun, and on JS through Node
and Bun.

#### Scenario: A library imports only logging

- **WHEN** an isolated consumer imports the logging root
- **THEN** it acquires no async, hosting, configuration, terminal, or filesystem dependency and its existing tests pass on all four targets

#### Scenario: Unsupported browser runtime

- **WHEN** an application runs in a browser or an embedded wasm host
- **THEN** pure rendering remains available and no process console or file sink is installed implicitly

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

### Requirement: Typed sink settings

Settings with rules SHALL use private value types and smart constructors with
typed failures. Output paths MUST be absolute and use an explicit base when
resolved from text. Size, retention, queue, and timeout limits MUST be positive.
Rolling policy, format, destination, theme, and color mode MUST be typed cases.

#### Scenario: Invalid limits fail before work starts

- **WHEN** settings contain a zero or negative byte limit, file count, queue capacity, or drain timeout
- **THEN** construction fails with the input and broken rule before any output is opened

#### Scenario: Typed defaults

- **WHEN** an application selects the standard settings
- **THEN** it receives valid typed defaults without parsing magic strings or numeric mode codes

### Requirement: One captured record per accepted event

A session SHALL capture one UTC timestamp and sequence for an accepted event
before it enters the queue. All destinations MUST use that timestamp and event
snapshot. The timestamp MUST record receipt at the session, not the later file
write. Error text MUST be captured before deferred delivery.

#### Scenario: A delayed write retains its timestamp

- **WHEN** an event is accepted just before UTC midnight and the writer drains it after midnight
- **THEN** every destination reports its captured time, while file selection uses the rolling clock rules

#### Scenario: Two destinations observe one record

- **WHEN** one session sends an event to the console and a file
- **THEN** both render the same timestamp, level, category, template, properties, message, and error text

### Requirement: Literate console output

The console SHALL support plain output and a Literate-style theme that
distinguishes literal text, structured values, severity, time, category, and
errors. It MUST retain the existing six level names and codes. Default output
MUST go to standard error; applications MUST be able to select standard output.
Whole events from one session MUST be written in receive order without interleaving.

#### Scenario: Styled values are distinct from text

- **WHEN** a color-enabled console writes an information event with string, number, boolean, and null properties
- **THEN** its output applies the defined value styles without changing the plain rendered message

#### Scenario: Application output stays separate

- **WHEN** a program writes JSON to standard output and uses the default console sink
- **THEN** the JSON stream contains no log record and the logs go to standard error

### Requirement: Explicit console color policy

Color mode SHALL be `Auto`, `Always`, or `Never`. Auto MUST emit ANSI styling
only when the selected destination reports support and is not redirected, the
terminal is not dumb, and `NO_COLOR` is not nonempty. Unknown capability MUST give
plain output. Always MUST explicitly force styling; Never MUST omit it.

#### Scenario: Redirected and unknown terminals stay plain

- **WHEN** Auto is selected and output is redirected or terminal capability is unknown
- **THEN** the output contains no formatter-generated escape sequences

#### Scenario: NO_COLOR and explicit force

- **WHEN** `NO_COLOR` is nonempty
- **THEN** Auto gives plain output, Always gives styled output by explicit request, and Never gives plain output

### Requirement: Log text cannot inject terminal commands

Console and readable file rendering SHALL escape input escape characters and
carriage returns. Newline continuations MUST be visibly indented. Formatter
styling MUST be reset after every styled event. Machine JSON output MUST encode
control characters as JSON data instead of emitting raw control sequences.

#### Scenario: A property contains an ANSI sequence

- **WHEN** a string property contains ESC followed by terminal control text
- **THEN** it appears as escaped text, cannot change terminal state, and is preserved as data when JSON is decoded

### Requirement: Readable and JSON Lines file formats

File sinks SHALL support UTF-8 text and JSON Lines without a BOM or color.
JSON Lines MUST write one object and LF per event, preserving captured time,
level, category, template, message, property values and error text. Schema
version 1 SHALL remain the default and keep all properties in order as an array.
Opt-in version 2 SHALL use named last-wins values and complete per-name history
as defined in object-json-properties.

#### Scenario: Structured values survive JSON output

- **WHEN** a record contains a number, nested object, repeated property name, and newline in error text and uses the default JSON policy
- **THEN** decoding its single JSON line recovers every property in order, including duplicate names, with its original JSON type

#### Scenario: Named JSON output

- **WHEN** a JsonLines sink selects NamedObject
- **THEN** its records use schema version 2 with named last-wins properties and complete duplicate history, without changing captured metadata

#### Scenario: Human-readable file output

- **WHEN** a text file receives a record with category and error
- **THEN** it contains a UTC timestamp, level code, category and message, followed by indented error text without color sequences

### Requirement: Bounded non-raising delivery

The logger receive operation SHALL remain synchronous and non-raising. Admission
MUST bound queued event count and encoded payload bytes, including all selected
destinations and the in-flight record. A full queue MUST discard the newest
incoming record without blocking, record the loss, and continue serving already
accepted records. Oversized records MUST be counted separately.

#### Scenario: A slow writer cannot grow the queue without limit

- **WHEN** the writer is stalled and input exceeds either queue limit
- **THEN** log calls return, existing accepted records keep their order, and each rejected record is counted

#### Scenario: A record exceeds its own limit

- **WHEN** one encoded record exceeds the configured maximum record size
- **THEN** it is rejected and reported as oversized without truncating the record or evicting earlier records

### Requirement: Sink failures are observable and isolated

A failed destination SHALL report a typed failure with its operation and target
without raising from a log call or logging recursively. A destination write failure
MUST stop further writes to that destination for the session; other destinations
MUST continue. Partially failed writes MUST NOT be retried automatically as if
no bytes had been written. Status reads MUST be immutable snapshots.

#### Scenario: File output fails but console output survives

- **WHEN** a file write fails after the session starts
- **THEN** the failure and unwritten records are reported, console delivery continues, and later log calls do not raise

#### Scenario: Retention deletion fails

- **WHEN** the writer cannot delete an old owned file
- **THEN** it reports that retention failure, keeps the successfully opened active file, and does not discard the current event

### Requirement: Combined time and size rolling

Files SHALL roll on UTC day, byte size, or both. The default MUST be both, with a
10 MiB limit. File selection MUST use a nondecreasing writer period even if the
wall clock moves backward. A nonempty file MUST roll before a record would exceed
the size limit. An empty file MUST accept one whole oversized record, within the
separate record limit, without an infinite rolling loop.

#### Scenario: One day has several size rolls

- **WHEN** the records of one UTC day exceed the configured file limit
- **THEN** they are written in order to successively numbered files without splitting a record across files

#### Scenario: The first event of the next day

- **WHEN** time rolling is enabled and a write occurs in a later UTC day
- **THEN** it selects a new day's file before writing, independent of daylight-saving changes

#### Scenario: A backward clock does not reopen an older period

- **WHEN** the writer has advanced to day 28 and the clock moves back to day 27
- **THEN** subsequent writes remain in the current period until a later period is observed

#### Scenario: Record larger than the file limit

- **WHEN** an accepted record exceeds the file limit but fits the record limit
- **THEN** it is written whole to one file and the following record rolls away from that oversized file

### Requirement: Exclusive ownership and restart behavior

A file set SHALL have one writer. A second session or process for that set MUST
fail visibly before writing or retention. A normal restart MUST inspect existing
owned files, append or advance by policy, and never truncate them. File resources
MUST remain unopened until the first event directed to that file set.

#### Scenario: Restart after a clean close

- **WHEN** a writer closes cleanly and a new session opens the same file set
- **THEN** the new writer retains the existing contents and continues the appropriate sequence

#### Scenario: Concurrent owner or stale ownership marker

- **WHEN** another active writer owns the file set, or on js the ownership marker exists
- **THEN** a new writer reports ownership unavailable, does not remove the marker and does not modify the files

#### Scenario: No event means no file output

- **WHEN** a session runs and closes without a file-directed event
- **THEN** it creates no log directory, log file, or ownership marker

### Requirement: Retention touches only the owned file set

Retention SHALL keep the newest configured count of files, including the active
file, or keep all files by explicit selection. The default MUST be 31. Cleanup
MUST run only after a replacement file opens successfully. It MUST match the
exact owned naming scheme and MUST NOT delete unrelated files, directories,
symbolic links, or the active file.

#### Scenario: Another file resembles a log

- **WHEN** the log directory contains owned rolls and unrelated files with a similar prefix
- **THEN** cleanup removes only old regular files that match the complete owned scheme

#### Scenario: A new roll cannot open

- **WHEN** opening a replacement file fails
- **THEN** retention does not delete older files to try to make the failed roll appear successful

### Requirement: Explicit drain and close

A session SHALL expose async drain and idempotent close operations with bounded
completion and a report of writes, drops, and failures. Drain MUST cover the
records accepted before its sequence barrier. Close MUST stop admission, drain
accepted records, and close owned resources. Completion MUST mean writes reached
the OS or stream callback, not crash-proof durable storage.

#### Scenario: Producers continue during drain

- **WHEN** a drain starts and other producers later enqueue records
- **THEN** drain waits for its captured barrier rather than waiting forever for a permanently empty queue

#### Scenario: Repeated close and writes after close

- **WHEN** close is called twice and a caller then invokes the receive operation with an existing event
- **THEN** resources close once, the report remains available, the late event is counted as rejected without raising, and level methods see the closed logger as disabled

### Requirement: Host logs drain before process exit

Opt-in host logging SHALL remain active through service shutdown, stopped
callbacks, and final host error reporting, then drain before the console driver
returns or exits. Final drain MUST be bounded and protected from the first
cancellation. A second signal or forced termination retains immediate-exit
behavior and carries no delivery guarantee.

#### Scenario: Shutdown hook and final report are logged

- **WHEN** a hosted program logs from stop hooks and a stopped callback, reports a command failure, and shuts down normally or on its first signal
- **THEN** the accepted records and final report complete before native exit or JS driver completion, within the drain bound

#### Scenario: Drain failure preserves the primary exit reason

- **WHEN** closing logs fails after the application has selected a usage, command, or signal exit code
- **THEN** the existing exit-code precedence is preserved, while a drain failure after an otherwise successful run gives exit code 1

#### Scenario: Cancellation or timeout before service startup

- **WHEN** a run is cancelled or fails before start hooks finish, or service shutdown times out
- **THEN** the logging finalizer is still attempted once and is not skipped with the remaining service hooks

### Requirement: Enclosing signal ownership through the logging bridge

The public console logging bridge SHALL accept an optional `SignalProbe` on
both entry points and pass it unchanged to the console driver. Omitted probes
SHALL preserve default handlers. Supplied probes SHALL preserve the first true
signal, its `StopReason` and its exit code through hosted cleanup and final drain.
The enclosing owner SHALL retain listener and second-signal ownership.

#### Scenario: Parent-owned non-yielding worker
- **WHEN** the parent receives SIGINT or SIGTERM while a JavaScript worker polls its lifetime without yielding
- **THEN** the logging bridge observes the supplied consuming probe, stops with the actual signal reason, drains accepted records and retains code 130 or 143
- **AND** the bridge installs no competing listeners and removes none of the parent's listeners

#### Scenario: Signal remains authoritative during finalization
- **WHEN** a consuming probe reports a signal and session cleanup runs
- **THEN** later reads and a delivery failure cannot replace the signal exit code

### Requirement: Session-aware hosted diagnostic shutdown

The bridge SHALL provide an additive `run_with_session` entry point whose host
factory receives its actual opaque runtime session. A host service MAY close
that session before later stop hooks. Close SHALL drain previously accepted
records within its limit, accounting for failures. Existing `run` callers SHALL
retain their logger factory and default open-through-stop behavior.

#### Scenario: Diagnostic drain precedes telemetry flush
- **WHEN** telemetry starts before a diagnostic service and the diagnostic stop hook closes the session
- **THEN** diagnostic records accepted before close are written or accounted for before telemetry stops
- **AND** repeated hosted close and bridge finalization do not close resources again

### Requirement: Unconditional session finalization

The bridge SHALL always finalize the same session and report delivery failures,
safely when a hosted service already closed it. Early hosted close SHALL stop
admission. Later log attempts SHALL not reopen the session. Protected cleanup
SHALL remain independent of successful startup and stop hooks.

#### Scenario: Cleanup cannot depend on a successful stop hook
- **WHEN** startup fails, a shutdown deadline skips or times out the diagnostic stop hook, or the bridge is cancelled
- **THEN** unconditional session cleanup still drains accepted records within its own limit and releases resources

#### Scenario: Records after hosted close
- **WHEN** later stopped events, telemetry hooks or failure reports attempt to log after hosted close
- **THEN** the logger rejects those records, counts direct attempts as closed and remains closed
- **AND** default failure diagnostics still reach standard error outside the closed logger

### Requirement: Session and per-sink category filtering
`SessionSettings`, `ConsoleSink`, and `FileSink` SHALL support category
`FilterRules` in addition to the existing `minimum` shorthand. A sink without
explicit sink rules SHALL inherit the session's default `FilterRules`; a sink
with explicit rules SHALL evaluate its own rules. `SessionLogger` SHALL
implement `enabled_for` by checking whether the session is open and any
non-failed destination accepts that category and level. Existing `minimum=`
constructors SHALL keep their current behavior.

#### Scenario: Per-sink rules route one event differently to console and file
- **WHEN** a session has a console sink with default `Warning` and a file sink with default `Information` plus `"morphir.build"` set to `Debug`, and a `"morphir.build"` logger writes a `Debug` event and an `Error` event
- **THEN** the file sink writes both events and the console sink writes only the `Error` event

#### Scenario: SessionLogger fast-paths disabled categories
- **WHEN** every destination of a session disables `Debug` for `"morphir.http"`
- **THEN** `session.logger().enabled_for(Some("morphir.http"), Debug)` returns `false` and a `"morphir.http"` wrapper builds no event for `debug` calls

#### Scenario: Existing minimum parameter stays compatible
- **WHEN** a caller constructs `ConsoleSink::new(minimum=Warning)` or `FileSink::new(dir, stem, minimum=Debug)` without `FilterRules`
- **THEN** each sink behaves identically to a `FilterRules` whose default is `AtLeast(minimum)` with no category overrides

### Requirement: Dynamic sink filtering
`SessionSettings` SHALL allow a session to bind to a `FilterSwitch` so an
application can change active category rules while the session runs without
restarting the writer task or reopening log files. A destination's effective
filter SHALL observe switch updates on subsequent log calls and `enabled_for`
checks.

#### Scenario: Live switch enables debug records in an active session
- **WHEN** a running session uses a `FilterSwitch` initialized to default `Warning`, drops a `Debug` event for `"morphir.build"`, updates the switch to allow `Debug` for `"morphir.build"`, and writes a second `Debug` event
- **THEN** the first event is not admitted, the second event is delivered to active destinations, and the session closes cleanly with one written record

### Requirement: Context in formatted outputs
`LogRecord::capture` SHALL snapshot both context properties and template-bound
properties from the `LogEvent`. `format_json_line` (schema version 1) and
`format_json_object_line` (schema version 2) SHALL include context properties
in outer-to-inner order before template-bound properties under `properties`,
preserving JSON types and control-character escaping without changing the schema
version numbers.

#### Scenario: JSON Lines v1 includes context before event properties
- **WHEN** an event with context `[("RequestId", "req-42")]` and template `"Loaded {Count}"` with argument `3` is formatted with `format_json_line`
- **THEN** the decoded JSON line has `schemaVersion` equal to `1` and `properties` equal to `[{"name":"RequestId","value":"req-42"},{"name":"Count","value":3}]`

#### Scenario: Event without context keeps identical JSON Lines output
- **WHEN** an event with empty context is formatted with `format_json_line` or `format_json_object_line`
- **THEN** the output is byte-for-byte identical to the output before context enrichment

### Requirement: Opt-in console and text context rendering
Console and readable text formatting SHALL omit context properties by default so
existing console and text layouts stay unchanged. `ConsoleSink`, `FileSink`
(for `Text`), and the pure formatters SHALL provide an opt-in `include_context`
option (default `false`). When enabled on an event with non-empty context, the
renderer SHALL display context pairs in outer-to-inner order with control
characters escaped and, under `Theme::Literate`, with ANSI reset before line
end.

#### Scenario: Default console and text output stay unchanged
- **WHEN** an event with context `[("RequestId", "req-42")]` is written to a default `ConsoleSink` or default `Text` `FileSink`
- **THEN** the rendered line matches the layout without context

#### Scenario: Opt-in context rendering escapes terminal control characters
- **WHEN** `include_context=true` is enabled and an event has context `[("RequestId", "req-42"), ("Note", "\u{1b}[2J")]`
- **THEN** the rendered console and text output display both context entries with `\x1b` escaped and no raw caller escape sequence

### Requirement: Config-driven console host bridge
`moonrockz/moon-lander-hosting/logging` SHALL add config-driven entry points
(`run_configured` and `run_configured_with_session`) on `native` and `js`. They
SHALL parse CLI arguments and load `Config` before starting the session, bind
`SessionSettings` from the configured section (default `"logging"`, default
`base_dir` equal to `content_root`), and pass the logger or session to the host
factory. Existing `run` and `run_with_session` callers SHALL remain unchanged.

#### Scenario: Help and invalid config create no log files or lock markers
- **WHEN** a config-driven console host runs with `--help`, or with a configuration file that fails parsing or logging binding
- **THEN** no log directory, log file, or ownership marker is created, help exits with code 0, and config errors are written through the host's standard stderr failure reporter

#### Scenario: CLI override controls session filtering and file output end to end
- **WHEN** a config-driven console host maps `--log-level` to `logging.level`, loads a file defining `logging.files.main`, and runs with `--log-level Debug`
- **THEN** the session starts with the merged settings, delivers `Debug` records to the bound destinations, and drains and closes cleanly before process exit

#### Scenario: Post-config session preserves drain, signal, and completion guarantees
- **WHEN** a config-driven console host receives a first signal, suffers a factory or hook failure, or hits a shutdown timeout, with optional `signals` probe and `completed` callback
- **THEN** the started session drains unconditionally within its bound `drain_limit`, reports sink failures directly to stderr, preserves signal and failure exit-code precedence, and invokes `completed` once after finalization

### Requirement: End of the ownership

On native and wasm, the ownership of a file set SHALL be a lock of the operating
system that ends with the process, and the writer MUST NOT delete the locked file.
On js, the ownership SHALL be a marker file that the writer creates and deletes.

#### Scenario: Restart after a killed process on native and wasm

- **WHEN** the process of a writer is killed during a write, and a new process on native or wasm sends an event to the same file set
- **THEN** the new writer owns the set and appends its record without an action of a person

#### Scenario: A file without a lock

- **WHEN** a file with the name of the ownership marker exists, no process has a lock on it, and a writer on native or wasm sends its first event
- **THEN** the writer owns the file set and writes the event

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
