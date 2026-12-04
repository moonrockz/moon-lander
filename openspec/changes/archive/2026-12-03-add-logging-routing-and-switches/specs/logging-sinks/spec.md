# logging-sinks Delta Specification

## ADDED Requirements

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
