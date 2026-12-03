# Proposal

## Why

A single authenticated SignalR frame of less than the default 32768-byte size limit can hold 16000 nested JSON arrays or objects. On MoonBit 1.0.0-rc1, `@json.parse` switches to a heap stack past its internal threshold and returns the deep `Json` tree without an error. `HubValue::from_json` and `HubValue::to_json` then recurse on that tree and overflow the call stack, which stops the server or client process on native (`0xc00000fd`), wasm, wasm-gc and js.

Example: a local Mission Control server had to lower `max_message_size` to 2048 bytes to stop a logged-in view from crashing the server. That workaround drops the connection when a user adds a folder path longer than about 1900 bytes from the UI.

## What Changes

- Add `DepthLimit`, a parsed positive limit in `moonrockz/signalr`, with `DepthLimit::levels`, `DepthLimit::to_levels` and `DepthLimit::default_message_depth()` (64 levels, matching ASP.NET Core SignalR and `System.Text.Json`).
- Add `LimitError::NotPositiveDepth(levels~ : Int32)` for a non-positive depth limit.
- Add `ProtocolError::MessageTooDeep(limit~ : Int32)` for a JSON message or value that has more nesting levels than the limit.
- Enforce the nesting depth limit before `@json.parse` runs in `HubMessage::parse`, `HandshakeRequest::parse`, `HandshakeResponse::parse`, `NegotiateResponse::parse` and `HubValue::parse_json`, and in `HubValue::from_json`, with default `DepthLimit::default_message_depth()`.
- Make `HubValue::from_json` and `HubValue::to_json` iterative so neither incoming conversion nor outgoing serialization overflows the call stack on any target.
- Add `max_message_depth~ : DepthLimit` (default 64) to `ProtocolState::server`, `ProtocolState::client`, `ServerOptions::new` and `ClientOptions::new`.
- Add optional `max_message_size? : SizeLimit` (default `None`) to `ClientOptions::new` so a client can also bound received message size.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `signalr-protocol`: Add a JSON nesting depth limit requirement for protocol parsing and `HubValue` conversion, and require stack-safe serialization of `HubValue`.
- `signalr-server`: Add a message nesting depth limit requirement (default 64, configurable on `ServerOptions`).
- `signalr-client`: Add received message depth and size limit requirements on `ClientOptions` (default depth 64, size optional).

## Tracking

The owner approved the change and its release on 2026-12-03. Epic `lander-ndy` (`lander-ndy.1`, `lander-ndy.2`).

## Impact

- `pkgs/signalr`: `limits.mbt`, `protocol_error.mbt`, `json.mbt`, `handshake.mbt`, `negotiate.mbt`, `messages.mbt`, `protocol_state.mbt` and their tests and `pkg.generated.mbti`.
- `pkgs/signalr/server`: `options.mbt`, `session.mbt`, tests and `pkg.generated.mbti`.
- `pkgs/signalr/client`: `client.mbt`, tests and `pkg.generated.mbti`.
- `pkgs/signalr/README.mbt.md`, `pkgs/signalr/client/README.mbt.md` and `docs/guides/signalr/production.md`.
- `moon-lander-hubs/hosting` needs no code change because it passes `ServerOptions` through.

## Out of scope

- HTTP request header size limits in `moonbitlang/core/async/http`.
- Per-array element count, object key count or string length limits beyond `max_message_size`.
- Changing `HubValue` `Eq`, `Hash` or `Debug` derives for programmatically constructed values deeper than the receive limit.
