# Proposal

## Why

Moon-Lander applications have no real-time channel between a server and its web
clients. ASP.NET Core SignalR solves this with a proven model: typed two-way calls,
streams and cancellation, sent to all clients, the caller, the others, one
connection, a group or a user. The owner wants that model in Moon-Lander, with wire
compatibility, so that Moonbase UIs, Node and Bun programs, .NET clients and
ASP.NET Core hubs can talk to Moon-Lander programs.

Example: a browser uses the stock `@microsoft/signalr` client and calls
`sendMessage("ana", "hi")` on a Moon-Lander hub. The hub sends `receiveMessage` to
the other members of the group. A .NET 11 client in the same group gets the message.
The same hub server also runs under `moonx`.

The owner decided to follow the SignalR protocol exactly. SignalR already defines
streams, cancellation, keep-alive, close and reconnect, so Moon-Lander does not
invent its own protocol.

## What Changes

- New standalone module `moonrockz/signalr` (`pkgs/signalr`). Like
  `moonrockz/openrpc`, it imports no Moon-Lander module.
  - Root package (all four targets, pure): the SignalR hub protocol with JSON
    encoding, the record separator framing, the handshake, the negotiate payloads,
    the invocation state machines, a format-neutral `HubValue` tree and `Codec[T]`
    combinators with System.Text.Json Web defaults. Decoding runs the smart
    constructors of domain types. Typed `HubMethod` and `ClientMethod` values make
    the contract in code, with explicit registration.
  - `server`: the negotiate endpoint and the WebSocket transport on
    `moonbitlang/core/async`, on native and on wasm under Moonrun and `moonx`.
  - `client`: native with core async `@websocket` and `@http`; js with core async
    `@http` for negotiate and a TypeScript adapter only for the Web `WebSocket`
    (browser, Node.js and Bun).
- New optional framework module `moonrockz/moon-lander-hubs` (`pkgs/hubs`): the hub
  registry and addressing (All, Caller, Others, Client, Group, User) as values, a
  runtime with one actor for each connection and a group actor, and a `hosting`
  package that runs the hub server as a hosted service with a graceful drain.
- Authentication through an injected authenticator. It gives a typed `Identity`
  with a `UserId`, from the bearer header or the `access_token` query value, as
  SignalR accepts them. Each method binding can have an authorization policy. Logs
  never show `access_token`.
- Compatibility baseline .NET 10, plus the two .NET 11 additions: cancellation of a
  non-streaming invocation, and the `/refresh` endpoint (its implementation is
  out of scope).
- A compatibility suite: C# fixtures under `tests/` (an ASP.NET Core hub and a .NET
  client for `net10.0` and `net11.0`), `@microsoft/signalr` 10.x and 11.x on
  Node.js and Bun, and one shared scenario list. Every scenario runs on each pair
  of a Moon-Lander side with a supported partner. Our server runs native and on
  wasm under `moonx` with a policy. A new `mise run check:signalr` task runs it.
- mise pins the .NET SDKs 11.0.100 and 10.0.403 through `core:dotnet`, and a
  `global.json` pins SDK 11.0.100.
- AGENTS.md gets rules for the C# fixtures (unpublished, tests only) and for the
  WebSocket TypeScript adapter.

## Capabilities

### New Capabilities

- `signalr-protocol`: hub protocol messages, JSON encoding, framing, handshake,
  negotiate payloads, protocol errors and invocation state.
- `signalr-payload-codecs`: `HubValue`, `Codec[T]`, the default .NET payload
  mapping and decode errors.
- `signalr-server`: the negotiate endpoint, the WebSocket transport, keep-alive,
  close and the server targets.
- `signalr-client`: connection start, invocations, streams, cancellation and
  close on native and js.
- `signalr-hubs`: the typed contract, the hub registry, addressing, groups, the
  connection lifecycle and hosting.
- `signalr-authentication`: the authenticator, the identity, the method policies
  and token redaction.
- `signalr-compatibility`: the scenario list, the fixture matrix and the .NET 10
  and 11 version rules.

### Modified Capabilities

- `framework-modules`: a tenth framework module, `moonrockz/moon-lander-hubs`. It
  imports `moonrockz/signalr`, core, logging and actors, and hosting only from its
  `hosting` package. No framework module imports it. `moonrockz/signalr` imports
  no Moon-Lander module. Both share the version of the root `moon.mod`. "One async
  runtime" applies to both new modules.
- `framework-publication`: the release publishes `moonrockz/signalr` and
  `moonrockz/moon-lander-hubs`, and verifies their registry consumers.

## Tracking

No beads issue exists yet. Create the epic and one story for each task group when
`tasks.md` exists. The change `add-hosting-moonrun-driver` must land before task
5.4, the hosted hub service on wasm.

## Impact

- New modules `pkgs/signalr` and `pkgs/hubs`, registered in `moon.work`.
- `scripts/validate-packages.mbtx`: the new module and its dependency direction.
- New fixtures and suites under `tests/`, new `scripts/*.mbtx` tasks and a CI job.
- `.config/mise/config.toml` and `global.json`: .NET SDKs.
- Release allowlist and registry consumer checks for the two new modules.
- The README of `moonrockz/signalr` states that the library is not affiliated with
  Microsoft.

## Out of scope

- MessagePack encoding.
- Server-Sent Events and long polling transports.
- Stateful reconnect (`Ack` and `Sequence`).
- The `/refresh` endpoint and the close on authentication expiry.
- A backplane or scale-out across server instances.
- JSON-RPC, OpenRPC or AsyncAPI contract documents.
- A built-in JWT validator.
- A server on js (Node.js or Bun) and on wasm-gc.
- Use of `dotnetup`. Look at it again when it ships pinned versions or reaches
  general availability.
