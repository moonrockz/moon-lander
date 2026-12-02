# Tasks: Add SignalR hubs

Status: approved by the owner on 2026-12-01. Epic `lander-oyb`. Each group lands its
own tests and runnable documentation. Group 5 (task 5.4 on wasm) waits for the
Moonrun driver of `add-hosting-moonrun-driver` (`lander-991.2`).

## 1. SignalR module and payload codecs

Bead: lander-oyb.1

- [x] 1.1 Add the module `moonrockz/signalr` in `pkgs/signalr` at the shared version, register it in `moon.work` and the version script, keep it private until group 8, and add its rule to `scripts/validate-packages.mbtx` (no Moon-Lander module, no external module); verify with `mise run validate` and a test of `validate-packages` that rejects a framework import
- [x] 1.2 Add the domain types `HubName`, `MethodName`, `InvocationId`, `StreamId`, `ConnectionId`, `ConnectionToken`, `UserId`, `GroupName` and `EndpointPath` with smart constructors and typed errors; verify each rule with values on each side of its limit, and that `ConnectionToken` prints `[REDACTED]`, on all four targets
- [x] 1.3 Add `HubValue` with ordered maps and unique keys; verify the duplicate-key error and the key order on all four targets
- [x] 1.4 Add `Codec[T]` with the scalar, bytes, timestamp, enum, array, tuple, record and `parse` combinators and the System.Text.Json Web defaults; verify the round trips, the decode paths, the smart-constructor errors, camelCase names, numeric enums, Base64 bytes and the safe-integer limit (9007199254740991 and 9007199254740992) on all four targets
- [x] 1.5 Write `pkgs/signalr/README.mbt.md` with runnable codec examples and the statement that the library is not affiliated with Microsoft; verify that `mise run test` runs the examples on all four targets and that `mise run lint` accepts the `pkg.generated.mbti`

## 2. Protocol core

Bead: lander-oyb.2

- [x] 2.1 Add the message types 1 to 7, the JSON reader and writer with strict fields and headers, and the record separator framing; verify the scenarios of "Record separator framing", "Message types", "Strict message fields" and "Completion holds a result or an error" on all four targets
- [x] 2.2 Add the handshake and the negotiate payloads, with the connection token as a private value; verify the handshake scenarios, the version 1, redirect, error and unknown-property cases, and that a debug view of a negotiate result hides the token
- [x] 2.3 Add the pure protocol state machine (PROTO-1) with the invocation, stream, upload-stream and cancellation rules and the ID length limit (PROTO-2); verify each scenario of "Invocation identifiers", "Invocation state rules", "Streaming invocations", "Upload streams" and "Cancellation" as a unit test with no transport
- [x] 2.4 Add `HubMethod`, `ClientMethod` and `HubContract` with the duplicate-name check, and an in-memory transport pair; verify a full invoke, stream and cancel exchange between a client and a server state machine on all four targets with no event loop
- [x] 2.5 Document the protocol core with a runnable in-memory example; verify it runs on all four targets

## 3. Server

Bead: lander-oyb.3

- [x] 3.1 Spike: serve one handshake and one invocation with core async `@http.Server` and `@websocket` on native and on wasm under `moonx` with a bind-only policy; record the result in design.html (SRV-1) and revise the server targets before 3.2 if wasm cannot serve
- [x] 3.2 Add endpoint routing, negotiate (versions 0 and 1), connection IDs and tokens from `@env.rand` through an `Entropy` input (SRV-2), and the WebSocket transport with the `id` lookup by token (version 1) or by connection ID (version 0) and the `404` and `409` cases; verify with fixed entropy, the version 0 negotiate then upgrade, and real sockets on native and wasm
- [x] 3.3 Add the `Clock` input (SRV-3) with keep-alive, client timeout, handshake timeout and negotiate expiry, and the maximum message size; verify the timeout scenarios on a manual clock and the 32768 and 32769 byte cases
- [x] 3.4 Add error texts with detailed errors off by default, and the graceful drain with its report (SRV-4); verify the drain scenarios and both error forms
- [x] 3.5 Add a smoke test where `@microsoft/signalr` 11.x in Node.js invokes a method on the native server and on the server under `moonx`; verify it passes through a mise task, with process lifecycle in a MoonBit task script
- [x] 3.6 Document the server and the minimal Moonrun policy; verify the documented policy and `moonrun` command run as written (SRV-1)

## 4. Client

Bead: lander-oyb.4

- [x] 4.1 Add the client connection start with negotiate, redirect (at most 100), skip negotiation and the handshake on native; verify each start failure names its step, against the group 3 server
- [x] 4.2 Add invoke, send, stream, client method handlers, keep-alive, close and the `PeerProfile` rule for cancellation (WIRE-2, CLI-2); verify the scenarios of "Invocations from the client", "Client methods", "Cancellation from the client", "Client keep-alive" and "Close and disconnect" on native
- [x] 4.3 Add the TypeScript WebSocket adapter in `pkgs/signalr/adapters/websocket/`, its generation through a moonx build script with a staleness check, and the AGENTS.md paragraph for it; verify `mise run check` rejects a stale bundle
- [x] 4.4 Run the js client in Chromium, Node.js and Bun with the access token rules (header where the runtime permits, `access_token` in a browser); verify one program source completes the same invocation on the three hosts
- [x] 4.5 Document the client for native and js; verify the examples compile on native and js

## 5. Hubs module and runtime

Bead: lander-oyb.5

- [x] 5.1 Add the module `moonrockz/moon-lander-hubs` in `pkgs/hubs`, register it in `moon.work` and the version script, keep it private until group 8, add its dependency rules to `scripts/validate-packages.mbtx`, and update the module list in AGENTS.md and README.md; verify the scenarios of the `framework-modules` delta with `mise run validate` and its script tests
- [x] 5.2 Add the handler binding with the missing-handler check (CON-1), `Target` addressing values, hub errors for clients and the recording hub context; verify a handler unit test that reads its targets with no connection, and the scenarios of "Complete handler binding", "Invalid arguments" and "Hub errors for clients"
- [x] 5.3 Add the runtime with one connection actor, the groups actor, bounded outgoing queues, calls to one client with a result and the connection lifecycle (HUB-1, HUB-2); verify the addressing, group, order, slow-connection and lifecycle scenarios on native and wasm
- [x] 5.4 Add the hosted service in `moon-lander-hubs/hosting` (HUB-3); verify the stop-request and port-in-use scenarios on native, and on wasm under `moonx` after `add-hosting-moonrun-driver` lands
- [x] 5.5 Write `pkgs/hubs/README.mbt.md` with the chat example; verify the examples run with `mise run test`

## 6. Authentication

Bead: lander-oyb.6

- [x] 6.1 Add credentials from the bearer header and `access_token` with the header first, the injected authenticator, `Identity` and `401` and `403` replies (AUTH-1); verify the scenarios of "Credentials from the request", "Injected authenticator" and "Identity and user ID"
- [x] 6.2 Add method policies and the hub policy; verify the refused-method and refused-connection scenarios, also from the client of group 4
- [x] 6.3 Add token redaction in request logs, errors and debug views on server and client; verify the request-log scenario and a test that no log line holds a token
- [x] 6.4 Document authentication and the `access_token` exposure; verify the example authenticator compiles

## 7. Compatibility suite

Bead: lander-oyb.7

- [x] 7.1 Pin `dotnet = ["11.0.100", "10.0.403"]` through `core:dotnet` and add `global.json` with SDK 11.0.100 (QUAL-2); verify `mise install` gives both runtimes and that `check:signalr` fails on SDK drift
- [x] 7.2 Add the C# hub and client fixtures for `net10.0` and `net11.0` under `tests/signalr-dotnet` as private test code, and the AGENTS.md rule for them; verify each runs on its own runtime with `DOTNET_ROLL_FORWARD=LatestPatch` (QUAL-2)
- [x] 7.3 Add the scenario list as data in `tests/signalr-scenarios` with the lowest .NET version of each scenario, and the drivers for the MoonBit client, the .NET client and `@microsoft/signalr` 10.x and 11.x on Node.js and Bun; verify each driver runs every scenario ID that the list gives it
- [x] 7.4 Add `scripts/check-signalr.mbtx` and `mise run check:signalr` with the full matrix of QUAL-1, including the server under `moonx`; verify that every supported pair passes, that a missing pair fails, and that a forced scenario failure exits nonzero and names the pair and the scenario
- [x] 7.5 Record in design.html the answers to the open questions (Close on a graceful stop, ID form), and update SRV-2 and SRV-4 if ASP.NET differs; verify the matching scenarios pass
- [ ] 7.6 Add the CI job for `check:signalr` on Linux and macOS (QUAL-3); verify it runs on the pull request and that `ci-ok` depends on it

## 8. Publication and integration

Bead: lander-oyb.8

- [x] 8.1 Add both modules to the publication allowlist and the candidate consumers for `moonrockz/signalr` and `moonrockz/moon-lander-hubs` to the registry checks; verify the scenarios of the `framework-publication` delta with `mise run check:framework-registry`
- [x] 8.2 Add the docs site pages for SignalR hubs; verify `mise run build:site` and `mise run check:site` pass
- [ ] 8.3 Run `mise run format`, `mise run check`, `mise run check:signalr` and `mise exec -- openspec validate --all --strict`; verify all pass

## Workflow follow-up

- Follow AGENTS.md and CONTRIBUTING.md: the pull request of the last group archives the change; after the merge, close the beads with the PR and merge SHA, close the epic, and sync.
- Ask the owner before a release. The new modules publish only through `release.yml`.
