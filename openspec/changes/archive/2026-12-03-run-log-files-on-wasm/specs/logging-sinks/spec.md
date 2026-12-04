## ADDED Requirements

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

## MODIFIED Requirements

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

The optional `moonrockz/moon-lander-logging-hosting-async` module SHALL own runtime
sessions and sinks without importing configuration or hosting. Its root settings
and reports MUST remain portable. `hosting/logging` MUST contain only the host
lifecycle bridge over that lower runtime, with explicit native/js support. The
runtime MUST support native, wasm under Moonrun, and js, and MUST NOT build for
wasm-gc.

#### Scenario: Standalone sinks do not import the application host

- **WHEN** an isolated native or Node/Bun consumer imports the optional logging runtime
- **THEN** it can use console and file sinks without resolving configuration or hosting modules

#### Scenario: Portable settings and explicit runtime target limits

- **WHEN** consumers compile the optional module root on all four targets and attempt to import its runtime on unsupported targets
- **THEN** settings and report values compile on all four targets, while unsupported runtime imports fail with a target diagnostic instead of providing a silent sink

#### Scenario: A command under Moonrun writes a log file

- **WHEN** a wasm program that Moonrun runs sends an event to a file destination
- **THEN** the file has the same record as the one that the native build of the program writes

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
