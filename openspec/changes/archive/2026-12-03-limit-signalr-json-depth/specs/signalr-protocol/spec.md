## ADDED Requirements

### Requirement: JSON nesting depth limit

The protocol SHALL reject a JSON message or payload value whose array and object nesting exceeds the depth limit, default 64 levels counted from the JSON root, with a typed protocol error (`MessageTooDeep`) that names the limit. The depth limit MUST be a parsed positive value (`DepthLimit`). The depth check MUST NOT rely on `@json.parse` to reject deep input, and `HubValue::from_json` and `HubValue::to_json` MUST NOT overflow the call stack on any target.

#### Scenario: Message at and above the default depth limit

- **WHEN** `HubMessage::parse` reads an Invocation whose total JSON nesting depth is 64 levels, and then one whose total depth is 65 levels
- **THEN** the first succeeds and the second raises `MessageTooDeep(limit=64)`

#### Scenario: Brackets inside strings do not count as nesting

- **WHEN** `HubMessage::parse` reads an Invocation with a string argument that holds 200 `[` characters and escaped quotes
- **THEN** the message succeeds and its depth counts only JSON arrays and objects outside strings

#### Scenario: Deep JSON in handshake, negotiate and direct value conversion

- **WHEN** `HandshakeRequest::parse`, `HandshakeResponse::parse`, `NegotiateResponse::parse`, `HubValue::parse_json` or `HubValue::from_json` gets an input deeper than the limit
- **THEN** each raises `MessageTooDeep` with the limit without overflowing the stack

#### Scenario: Protocol state closes on excessive depth

- **WHEN** an open `ProtocolState` receives a frame whose JSON depth exceeds `max_message_depth`
- **THEN** it emits `Violation(MessageTooDeep(limit~))`, sends a `Close` message that names the limit with `allowReconnect: false`, and closes the connection

#### Scenario: Deep outgoing payload value does not overflow the stack

- **WHEN** a program builds a nested `HubValue` of 3000 array or map levels and calls `HubValue::to_json` and `HubValue::to_json_text`
- **THEN** the serialization completes without a stack overflow on wasm, wasm-gc, js and native

#### Scenario: Non-positive depth limit is rejected

- **WHEN** a program calls `DepthLimit::levels(0)` or `DepthLimit::levels(-1)`
- **THEN** each raises `LimitError::NotPositiveDepth` with the rejected value
