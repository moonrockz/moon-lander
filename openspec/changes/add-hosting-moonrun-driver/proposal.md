# Proposal

## Why

The owner wants a Moon-Lander SignalR hub server to run under `moonx` (change
`add-signalr-hubs`). `moonx` runs a program only as linear-memory wasm in Moonrun.
Under Moonrun, `moonbitlang/core/async` has an event loop, sockets, HTTP,
WebSocket and signals.

The host cannot use them. On wasm, the host has only the embedded driver
(`run_embedded`). That driver is synchronous: a hook or command that waits fails
with `SuspendError`, and the driver has no signals and no shutdown timeout. A
server must wait in its accept loop, so it cannot run as a hosted service on wasm.

Example: `moonx acme/chat/server --experimental-policy chat.policy.json` starts.
The hosted hub service waits for the first connection. The embedded driver then
fails the run with `SuspendError`. Ctrl-C cannot stop the server gracefully.

## What Changes

- Add a Moonrun driver for wasm. It runs the host on the `moonbitlang/core/async`
  event loop, as the console driver does on native and js. It applies the
  shutdown timeout, and SIGINT and SIGTERM from Moonrun give a graceful stop.
- Interim signal limits (owner decision, 2026-12-01). Core async on wasm gives a
  signal only as a cancellation of the whole event loop, with no signal value. Until
  a pinned MoonBit release has a public signal observer (`moonbitlang/async#706`,
  `moonbitlang/core#5041`), the stop reason is the new `Signal(Unidentified)`, the
  process ends by the signal itself (a shell shows 130 or 143), and a second signal
  does not stop the process at once. These limits stay only until that fix lands.
- The embedded driver stays the default on wasm and the only driver on wasm-gc. A
  program selects the Moonrun driver explicitly, because a wasm build cannot know
  its runtime. A wasm program that does not select it must still load in a
  WebAssembly runtime other than Moonrun.
- Start with a spike. It finds out if a wasm module that contains the Moonrun
  driver, but calls only `run_embedded`, still loads outside Moonrun. The result
  decides if the driver is a separate package (for example `hosting/moonrun`) or a
  function in the hosting root package.
- Check if the conditional imports of MoonBit 1.0 (`#cfg(any(target=...))`)
  remove the `warnings = "-29"` override in `pkgs/hosting/moon.pkg`.
- Document a minimal Moonrun policy (`--experimental-policy`) for a hosted program.

**BREAKING**: `SignalKind` gets the case `Unidentified`, so code that matches every
case must add it. Programs that use `run_embedded` keep their behavior.

## Capabilities

### New Capabilities

- `moonrun-host-driver`: the Moonrun driver on wasm, its explicit selection,
  portable embedded modules, the interim signal stop, `SignalKind::Unidentified`,
  the shutdown timeout under Moonrun, and the documented Moonrun policy.

### Modified Capabilities

- `host-lifecycle`: the requirements of the console and embedded drivers name their
  driver, so they do not contradict the Moonrun driver. "Driver selection by target"
  names the explicit selection. "Stop on wasm and wasm-gc" and "Help and version on
  wasm and wasm-gc" apply to the embedded driver. "Signal identity", "Second signal
  stops at once" and "Exit codes" name the interim Moonrun exception. This delta came
  after the archive of `add-host-lifecycle` (task 4.2).

## Tracking

Owner approved on 2026-12-01. Epic `lander-991`, stories `lander-991.1` to `.4`. This
change must land before task 5.4 of `add-signalr-hubs` (the hosted hub service on
wasm). The SignalR server itself runs on wasm without the host, so groups 1 to 4
of `add-signalr-hubs` do not wait for this change.

## Impact

- `pkgs/hosting`: a new driver, its target table and its tests on wasm.
- `pkgs/lander`: the umbrella entry that selects a driver.
- Hosting documentation: the driver table and the Moonrun policy.
- CI: hosting tests and a signal scenario under Moonrun on wasm.

## Out of scope

- The console signal stub (`signal_stub.c`) and SIGQUIT on wasm. Moonrun decides
  which signals it delivers.
- wasm-gc. `moonbitlang/core/async` has no event loop there.
- WebAssembly runtimes other than Moonrun, except that the embedded driver must
  keep working in them.
- The `moonrockz/moon-lander-moonx` driver module. It must never share an
  executable with canonical async, and this change does not touch it.
- The SignalR hub server itself (`add-signalr-hubs`).
- The proper signal fix. A follow-up change adopts the upstream observer when a
  pinned MoonBit release has it, and removes the interim limits.
- A parent process that relays signals, and a patched copy of async.
