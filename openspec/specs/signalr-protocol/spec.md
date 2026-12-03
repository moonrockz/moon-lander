# signalr-protocol Specification

## Purpose

Read and write the messages of the ASP.NET Core SignalR hub protocol with JSON
encoding, so that Moon-Lander programs and real SignalR clients and servers
understand each other. The protocol values are pure and run on wasm, wasm-gc, js
and native.

Example of one exchange on a connection, each frame ends with the record separator
`0x1E` (shown as `<RS>`):

```text
client: {"protocol":"json","version":1}<RS>
server: {}<RS>
client: {"type":1,"invocationId":"1","target":"add","arguments":[1,2]}<RS>
server: {"type":3,"invocationId":"1","result":3}<RS>
```

## Requirements

### Requirement: Record separator framing

A text frame SHALL hold zero or more messages. Each message MUST end with the
record separator `0x1E`. A reader MUST give the complete messages of a frame in
order and keep an incomplete trailing message until more text arrives.

#### Scenario: Two messages in one frame

- **WHEN** a frame holds `{"type":6}<RS>{"type":6}<RS>`
- **THEN** the reader gives two Ping messages in that order

#### Scenario: A message split over two frames

- **WHEN** one frame holds `{"type":` and the next frame holds `6}<RS>`
- **THEN** the reader gives no message after the first frame and one Ping message after the second

#### Scenario: Written messages end with the separator

- **WHEN** the writer writes a Ping message
- **THEN** the text is `{"type":6}` followed by `0x1E`

### Requirement: Handshake

The first message from a client SHALL be a handshake request with the protocol
name and version `1`. The server MUST reply with an empty handshake response for
`json`, or with a response that holds an error for any other protocol, and then
close. Handshake messages are JSON for every protocol.

#### Scenario: JSON protocol accepted

- **WHEN** a server gets `{"protocol":"json","version":1}<RS>` as the first message
- **THEN** it replies `{}<RS>` and accepts hub messages after it

#### Scenario: Unsupported protocol

- **WHEN** a server gets `{"protocol":"messagepack","version":1}<RS>`
- **THEN** it replies with a handshake response whose `error` names `messagepack` and closes the connection

#### Scenario: Hub message before the handshake

- **WHEN** the first message that a server gets is an Invocation
- **THEN** the server closes the connection without a handshake response

### Requirement: Message types

The protocol SHALL support the message types Invocation (1), StreamItem (2),
Completion (3), StreamInvocation (4), CancelInvocation (5), Ping (6) and Close (7)
with the fields and JSON property names of the SignalR hub protocol specification.
A type outside this set MUST give a typed protocol error that names the type.

#### Scenario: Read an Invocation

- **WHEN** the reader gets `{"type":1,"invocationId":"7","target":"send","arguments":["hi"],"streamIds":["s1"]}`
- **THEN** it gives an Invocation with invocation ID `7`, target `send`, one argument and the stream ID `s1`

#### Scenario: Read a Close with a reconnect hint

- **WHEN** the reader gets `{"type":7,"error":"restart","allowReconnect":true}`
- **THEN** it gives a Close message with the error `restart` that permits a reconnect

#### Scenario: Type of stateful reconnect

- **WHEN** the reader gets a message with `"type":8`
- **THEN** it gives a protocol error that names type 8 as not supported

### Requirement: Strict message fields

A message SHALL be a protocol error when a required field is missing, when a field
has the wrong JSON type, or when it has a field that its type does not define. The
`headers` field MUST be accepted on every message type except Ping, and its values
MUST be strings.

#### Scenario: Missing target

- **WHEN** an Invocation has no `target` field
- **THEN** the reader gives a protocol error that names `target`

#### Scenario: Unknown field

- **WHEN** a Ping message holds the field `extra`
- **THEN** the reader gives a protocol error that names `extra`

#### Scenario: Headers are kept

- **WHEN** an Invocation holds `"headers":{"trace":"abc"}`
- **THEN** the reader keeps the header `trace` with the value `abc` and the invocation is valid

### Requirement: Completion holds a result or an error

A Completion SHALL hold a result, an error or neither, and MUST NOT hold both. A
Completion with neither marks a method with no result. The protocol values MUST
make a Completion with both impossible to construct.

#### Scenario: Result and error together

- **WHEN** the reader gets `{"type":3,"invocationId":"1","result":1,"error":"x"}`
- **THEN** it gives a protocol error

#### Scenario: Completion of a method with no result

- **WHEN** the reader gets `{"type":3,"invocationId":"1"}`
- **THEN** it gives a Completion with no result and no error

### Requirement: Invocation identifiers

An invocation ID SHALL be a nonempty string of at most 128 characters that the
caller chooses for each connection. An Invocation without an ID MUST be a
non-blocking invocation. A longer ID MUST be a protocol error that names the
length limit.

#### Scenario: Non-blocking invocation

- **WHEN** an Invocation has no `invocationId`
- **THEN** the callee runs the method and sends no StreamItem and no Completion for it

#### Scenario: Limit of the ID length

- **WHEN** an invocation ID has 128 characters, and another has 129 characters
- **THEN** the first is accepted, and the second gives a protocol error

### Requirement: Invocation state rules

Each endpoint SHALL track the invocations that it started and the invocations that
it received. These cases MUST be protocol errors: an ID that the same endpoint
uses for an open invocation, a StreamItem or Completion for an unknown or finished ID, a
Completion with a result after a StreamItem, and a reply to a non-blocking
invocation.

#### Scenario: ID used again by the same endpoint

- **WHEN** a client sends two Invocations with the ID `4`, and the first one has no Completion yet
- **THEN** the server reports a protocol error for the second one

#### Scenario: The other endpoint uses the same ID

- **WHEN** the server invokes a client method with the ID `4`, and the client also invokes a hub method with the ID `4`
- **THEN** both invocations are valid

#### Scenario: Message after the completion

- **WHEN** a StreamItem arrives for an invocation that already has its Completion
- **THEN** the receiver reports a protocol error

#### Scenario: Result after stream items

- **WHEN** a Completion with a result arrives after a StreamItem for the same ID
- **THEN** the receiver reports a protocol error

### Requirement: Streaming invocations

A StreamInvocation SHALL get zero or more StreamItem messages and one Completion.
A Completion with an error MUST come after the stream items that arrived before
it. An Invocation of a streaming method, or a StreamInvocation of a method with a
single result, MUST complete with an error.

#### Scenario: Stream of three items

- **WHEN** a caller sends a StreamInvocation of a method that yields 1, 2 and 3
- **THEN** it gets three StreamItem messages in that order and then a Completion with no result

#### Scenario: Wrong invocation kind

- **WHEN** a caller sends an Invocation of a streaming method
- **THEN** it gets a Completion with an error and no StreamItem

### Requirement: Upload streams

An Invocation or StreamInvocation SHALL accept stream IDs. The caller MUST send
the items of each stream as StreamItem messages with that stream ID and end each
stream with a Completion. A stream ID MUST be unique among the stream IDs of that
caller on the connection.

#### Scenario: Upload of two items

- **WHEN** a client invokes a method with the stream ID `u1`, then sends two StreamItem messages and a Completion for `u1`
- **THEN** the method gets the two items in order and then the end of the stream

#### Scenario: Stream ID used again

- **WHEN** a client uses the stream ID `u1` in a second invocation while `u1` is still open
- **THEN** the server reports a protocol error

### Requirement: Cancellation

A CancelInvocation SHALL stop the StreamItem messages of a streaming invocation.
It MUST also be accepted for an Invocation that has an ID, as .NET 11 defines.
The callee MUST still send a Completion for a cancelled invocation, and MUST ignore
a CancelInvocation for an unknown ID.

#### Scenario: Cancel a stream

- **WHEN** a caller sends a CancelInvocation for an open stream
- **THEN** the callee sends no more StreamItem messages and sends a Completion for that ID

#### Scenario: Cancel a regular invocation

- **WHEN** a caller sends a CancelInvocation for an Invocation that runs
- **THEN** the callee requests cancellation of the method and sends a Completion for that ID

#### Scenario: Cancel an unknown invocation

- **WHEN** a caller sends a CancelInvocation with an ID that has no open invocation
- **THEN** the callee ignores it and keeps the connection open

### Requirement: Close message

An endpoint SHALL send a Close message before it ends the connection on purpose.
The Close message MUST hold an error only when the connection ends because of an
error, and MUST permit a reconnect only when the sender asks the client to connect
again.

#### Scenario: Server stops

- **WHEN** a server stops with a graceful drain
- **THEN** each client gets a Close message with no error before the server ends the connection

#### Scenario: Protocol error

- **WHEN** a server closes a connection because of a protocol error
- **THEN** the Close message holds an error that names the protocol error and permits no reconnect

### Requirement: Negotiate payloads

The protocol SHALL read and write the negotiate response of negotiate version 1:
`connectionId`, `connectionToken`, `negotiateVersion` and `availableTransports`
with transport names and transfer formats. It MUST also read the redirect form
(`url`, `accessToken`) and the error form (`error`), and MUST ignore properties
that it does not know.

#### Scenario: Version 1 response

- **WHEN** the reader gets a negotiate response with `negotiateVersion` 1, a connection ID, a connection token and the transport `WebSockets` with the format `Text`
- **THEN** it gives a negotiate result with those values

#### Scenario: Error response

- **WHEN** the reader gets `{"error":"This connection is not allowed."}`
- **THEN** it gives a negotiate refusal with that text

#### Scenario: Unknown property

- **WHEN** a negotiate response holds the property `useStatefulReconnect`
- **THEN** the reader ignores it and reads the other properties

### Requirement: Connection token stays private

The connection token SHALL be a value that is separate from the connection ID. Its
text form MUST NOT appear in a log message, an error text or a debug
representation. Only the transport request that needs it MUST read its text.

#### Scenario: Debug view of a negotiate result

- **WHEN** a program shows the debug representation of a negotiate result
- **THEN** the text shows the connection ID and does not show the connection token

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
