# Tasks: Limit SignalR JSON nesting depth

## 1. Depth limit type and stack-safe JSON conversion

- [x] 1.1 Add `DepthLimit`, `LimitError::NotPositiveDepth` and `ProtocolError::MessageTooDeep` (DEPTH-1); test boundary values (`0`, `-1`, `1`, `64`) and error messages
- [x] 1.2 Add the iterative pre-parse JSON depth check in `parse_json`, rewrite `HubValue::from_json` (with `max_depth~`) and `HubValue::to_json` iteratively, and plumb `max_depth~` through `HubMessage::parse`, `HandshakeRequest::parse`, `HandshakeResponse::parse`, `NegotiateResponse::parse` and `HubValue::parse_json` (DEPTH-2, DEPTH-3)

## 2. Protocol state, server and client wiring

- [x] 2.1 Add `max_message_depth~` to `ProtocolState::server`, `ProtocolState::client`, `ServerOptions::new` and `ClientOptions::new`, plus optional `max_message_size?` to `ClientOptions::new`, and pass `max_depth` into negotiate, handshake and hub message parsing (DEPTH-4)
- [x] 2.2 Add unit tests at exact boundaries (64 vs 65 levels for arrays and objects, brackets inside strings, handshake/negotiate/direct `from_json`, deep 3000-level `to_json`) and live server and client tests including a 16000-level frame while a second connection stays healthy
- [x] 2.3 Update `pkgs/signalr/README.mbt.md`, `pkgs/signalr/client/README.mbt.md` and `docs/guides/signalr/production.md`, run `mise run format`, `mise run check`, `mise run check:signalr` and `mise exec -- openspec validate --all --strict`
