# Proposal: Run the log files on wasm and end their ownership with the process

## Why

Two limits of the logging runtime stop a command that runs under Moonrun, such as
`mission-control`:

- The runtime has no wasm build. A command that `moonx` starts is a wasm program, so
  it cannot write a log file.
- A writer that a crash, a kill or a second Ctrl+C ends leaves its ownership marker.
  Each later writer then writes nothing until a person deletes the file.

## What Changes

- `moonrockz/moon-lander-logging-hosting-async/runtime` also builds for wasm, for
  programs that run under Moonrun. wasm-gc stays unsupported.
- On native and wasm, the ownership of a file set is a lock of the operating system on
  the file `<stem>.<extension>.lock`. The lock ends with the process. The file stays
  and has no meaning without a lock.
- On js, the ownership stays a file that the writer creates and deletes, because
  Node.js and Bun have no such lock.

No public API changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `logging-sinks`: the targets of the runtime, and the ownership after a crash.

## Out of scope

- The host bridge `hosting/logging` on wasm. It needs the console driver.
- A lock of the operating system on js.
- Two runtimes of different kinds (js with native or wasm) that write one file set.

## Impact

- `pkgs/logging-hosting-async/runtime` and its README files.
- `tests/logging-owner-program` (new), `tests/logging-sinks-acceptance` and
  `scripts/check-logging-sinks.mbtx`.
