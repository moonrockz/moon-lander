# signalr-client Specification

## Purpose

Connect a MoonBit program to a SignalR hub, a Moon-Lander hub or an ASP.NET Core
hub, and call its methods with typed values. The client runs on native and on js
in a browser, in Node.js and in Bun.

```text
connect(url)  -> negotiate (unless skipped) -> WebSocket -> handshake -> Connected
invoke / send / stream  ->  Completion / StreamItem
on(client method)       <-  Invocation from the server
stop()        -> Close message -> Disconnected
```

## Requirements

### Requirement: Connection start

A client SHALL start a connection with a negotiate request, a WebSocket with the
connection token, and the JSON handshake. When the program skips negotiation, the
client MUST open the WebSocket at once. A start MUST end as connected or as a typed
failure that names the failed step.

#### Scenario: Start with negotiate

- **WHEN** a client starts a connection to `http://127.0.0.1:5000/chat`
- **THEN** it sends `POST /chat/negotiate?negotiateVersion=1`, opens `ws://127.0.0.1:5000/chat?id=<token>` and completes the handshake

#### Scenario: Negotiate refused

- **WHEN** the negotiate response is `{"error":"not allowed"}`
- **THEN** the start fails with a negotiate failure that holds `not allowed`

#### Scenario: Handshake error

- **WHEN** the server replies to the handshake with an error
- **THEN** the start fails with a handshake failure that holds the server text

### Requirement: Negotiate redirect

A client SHALL follow a negotiate redirect to its `url` and use its access token
for the next requests. The client MUST stop after 100 redirects with a typed
failure.

#### Scenario: One redirect

- **WHEN** the negotiate response holds a `url` and an `accessToken`
- **THEN** the client negotiates at that URL with that token as its bearer token

### Requirement: Invocations from the client

A client SHALL invoke a hub method and wait for its typed result, send a
non-blocking invocation, and start a stream that gives typed items. A Completion
error MUST give a typed hub error that holds the text of the server.

#### Scenario: Invoke with a result

- **WHEN** a client invokes `add` with `(1, 2)` and the hub returns 3
- **THEN** the call gives 3

#### Scenario: Hub error

- **WHEN** the Completion for an invocation holds the error `denied`
- **THEN** the call raises a hub error that holds `denied`

#### Scenario: Send with no reply

- **WHEN** a client sends `log` as a non-blocking invocation
- **THEN** the Invocation has no invocation ID and the call returns when the message is written

### Requirement: Client methods

A client SHALL register a handler for each client method of the contract. An
Invocation from the server for a registered method MUST run its handler with the
decoded arguments. An Invocation for a method with no handler MUST be ignored and
reported to the program.

#### Scenario: Message from the server

- **WHEN** the server invokes `receiveMessage` with `("ana", "hi")`
- **THEN** the handler gets the user name `ana` and the text `hi`

#### Scenario: Method with no handler

- **WHEN** the server invokes `unknownMethod`
- **THEN** the client keeps the connection open and reports the method name

### Requirement: Cancellation from the client

A client SHALL cancel a stream and an invocation through the cancellation of the
calling task. For a stream the client MUST send a CancelInvocation. For a
non-streaming invocation it MUST send a CancelInvocation only when the program
declares a server of .NET 11 or later, or a Moon-Lander server.

#### Scenario: Cancel a stream

- **WHEN** the task that reads a stream is cancelled
- **THEN** the client sends a CancelInvocation for the stream ID and ignores later items

#### Scenario: Cancel an invocation with a .NET 10 server

- **WHEN** the program declares a .NET 10 server and cancels an invocation
- **THEN** the client sends no CancelInvocation and ignores the later Completion

### Requirement: Client keep-alive

A client SHALL send a Ping when it sent no message for the keep-alive interval,
default 15 seconds, and MUST close the connection when it got no message for the
server timeout, default 30 seconds. Tests MUST be able to replace the clock.

#### Scenario: Silent server

- **WHEN** the server sends nothing for 30 seconds on the test clock
- **THEN** the client closes the connection and reports a timeout

### Requirement: Close and disconnect

A client stop SHALL send a Close message and end the WebSocket. A Close message
from the server MUST end the connection, fail every open invocation with a
disconnect error, and give the program the error text and the reconnect hint.

#### Scenario: Server closes with an error

- **WHEN** the server sends a Close with the error `restart` and permits a reconnect
- **THEN** open invocations fail with a disconnect error, and the program gets `restart` and the reconnect hint

### Requirement: Access token

A client SHALL get its access token from a function that the program gives, before
each negotiate and each WebSocket start. It MUST send the token as a bearer header
for negotiate. For the WebSocket it MUST use the header where the runtime permits
one, and the `access_token` query value in a browser.

#### Scenario: Browser WebSocket

- **WHEN** a client on js in a browser starts a WebSocket with a token
- **THEN** the WebSocket URL holds the token in `access_token`

#### Scenario: Native WebSocket

- **WHEN** a native client starts a WebSocket with a token
- **THEN** the upgrade request holds `Authorization: Bearer <token>` and the URL holds no `access_token`

### Requirement: Client targets

The client SHALL run on native and on js. On js it MUST run in a browser, in Node.js
and in Bun with the same program source. The client MUST NOT need a Node.js module
or a browser global other than `fetch` and `WebSocket`.

#### Scenario: Same source on three js hosts

- **WHEN** one js client program runs in Chromium, in Node.js and in Bun against one server
- **THEN** it completes the same invocation on each host

### Requirement: Client message depth and size limits

A client SHALL enforce `max_message_depth` (default 64 levels) on negotiate responses, handshake responses and hub messages received from the server. `ClientOptions` SHALL also accept an optional `max_message_size` limit (default unlimited) for received frames. When a received frame exceeds either limit, the client MUST close the connection with a protocol error that names the limit.

#### Scenario: Deep negotiate or hub message closes the client connection

- **WHEN** a server sends a Completion or Invocation deeper than 64 levels to a client with default options
- **THEN** the client closes the connection without a stack overflow and reports a protocol error that names the 64-level limit

#### Scenario: Optional client message size limit

- **WHEN** a client sets `max_message_size` and receives a frame larger than that limit
- **THEN** the client closes the connection and reports a protocol error that names the byte limit
