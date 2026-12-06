# Proposal: Run the timeout and topic operations of the async mediator on wasm-gc

## Why

`moonrockz/moon-lander-mediator/async` builds on wasm-gc, but only its sender and its
basic middleware exist there. A library that publishes to an async topic, or that puts
the timeout middleware on a sender, does not compile for wasm-gc. Its author must put
a target condition on each use, or drop the target.

The cause is `moonbitlang/core/async`: it has no event loop on wasm-gc, and its
cancellation check, its task group and its timer stop the program without one. But
these three are necessary only for a handler that waits. In the embedded host of
wasm-gc, a handler cannot wait. The pinned toolchain now accepts a target condition on
an import and on a function, so the package can give each operation a second
implementation that uses no event loop.

## What Changes

- `timeout`, `topic`, `Topic::from_sync`, `Topic::add`, `Topic::use_`, `Topic::publish`
  and `Topic::publish_concurrent` also build on wasm-gc. The public API is then the
  same on all four targets.
- On wasm-gc, a handler that does not wait gives the same replies, errors, handler
  order and `PublishFailed` positions as on wasm, js and native.
- On wasm-gc, the package imports no `moonbitlang/core/async`.
- The acceptance suite runs the operations on wasm-gc in the embedded host.
- The manifests of the package and of its consumers use target conditions on imports.
  The `warnings = "-29"` overrides go away.

No public API changes on wasm, js or native.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `mediator-async`: the timeout and topic operations on wasm-gc, and the behavior of
  each one without an event loop.

## Tracking

- `lander-5pr`: the exploration of wasm-gc support that found this change and made its
  spike.
- `lander-9t0`: the target conditions on imports in the other manifests. It is a
  build-only change and is not part of this proposal.

## Out of scope

- An event loop on wasm-gc. A handler that waits stays the typed suspension failure
  of the embedded host.
- The timeout and topic operations in the embedded host on wasm. They use the event
  loop of Moonrun there, and they stop the program without it. A build cannot tell an
  embedded wasm host from Moonrun.
- wasm-gc support for the actor runtime, the logging runtime, the hubs, the SignalR
  server and client, and the plugin host. Each one needs an event loop, a socket, a
  file system or a process.

## Impact

- `pkgs/mediator/async`: `topic.mbt`, `timeout.mbt` (before: `timeout.runtime.mbt`),
  `moon.pkg` and `README.mbt.md`.
- `tests/mediator-composition-acceptance`: new tests for wasm-gc, and the manifest.
- `tests/registry-consumers/mediator`: the manifest.
- `scripts/check-mediator.mbtx`: its scratch consumer required a compile failure of
  `timeout` and `topic` on wasm-gc. It now requires a clean build on each target.
- `openspec/specs/mediator-async/spec.md`.
