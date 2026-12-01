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
  event loop, as the console driver does on native and js. It handles the signals
  that Moonrun delivers, applies the shutdown timeout and gives the same stop
  reasons and exit codes as the console driver.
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

No breaking change is planned: programs that use `run_embedded` keep their
behavior.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-lifecycle`: "Driver selection by target" adds the Moonrun driver on wasm.
  "Stop on wasm and wasm-gc" changes: the Moonrun driver handles signals, and
  the embedded driver still does not. This capability is in the open change
  `add-host-lifecycle`. That change must be archived before this change writes
  its delta spec.

## Tracking

No beads issue exists yet. Create the epic and its stories when `tasks.md` exists.
This change must land before group 2 (server on wasm) of `add-signalr-hubs`.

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
