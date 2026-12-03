# signalr-server Specification

## Purpose

Accept SignalR connections over HTTP and WebSocket at one endpoint, so that stock
SignalR clients and Moon-Lander clients can connect to a Moon-Lander program on
native and on wasm under Moonrun and `moonx`.

```text
POST /chat/negotiate?negotiateVersion=1   -> connectionId, connectionToken, transports
GET  /chat?id=<connectionToken>  (upgrade) -> WebSocket, then the handshake
GET  /chat?id=<connectionId>     (upgrade, negotiate version 0 only)
GET  /chat                       (upgrade) -> WebSocket with no negotiate
```

## Requirements

### Requirement: Endpoint path

A server SHALL serve one hub at an endpoint path that the program gives as a
parsed value. The negotiate URL MUST be the endpoint path followed by
`/negotiate`. When the program gives no fallback, a request for another path MUST
get `404 Not Found`.

#### Scenario: Request for another path

- **WHEN** the hub endpoint is `/chat`, the program gives no fallback, and a client sends `POST /news/negotiate`
- **THEN** the server replies `404 Not Found`

#### Scenario: Invalid endpoint path

- **WHEN** a program parses the text `chat` with no leading `/` as an endpoint path
- **THEN** the parse raises a typed error that names the text and the rule

### Requirement: Negotiate endpoint

A `POST` to the negotiate URL SHALL get a JSON response of negotiate version 1 with
a new connection ID, a new connection token and the transport `WebSockets` with the
formats `Text` and `Binary`. A request version above 1 MUST get version 1. A
request with no version MUST get version 0, which has no connection token.

#### Scenario: Negotiate version 1

- **WHEN** a client sends `POST /chat/negotiate?negotiateVersion=1`
- **THEN** the server replies `200` with `negotiateVersion` 1, a connection ID, a connection token and the `WebSockets` transport

#### Scenario: Version from a newer client

- **WHEN** a client sends `negotiateVersion=2`
- **THEN** the server replies with `negotiateVersion` 1

#### Scenario: Request with no version

- **WHEN** a client sends `POST /chat/negotiate` with no query value
- **THEN** the response has `negotiateVersion` 0, a connection ID and no connection token

### Requirement: Unpredictable connection identifiers

A connection ID and a connection token SHALL come from a cryptographically secure
random source, with at least 128 random bits each. A token MUST be different from
the connection ID. The random source MUST be an input of the server so that tests
can give fixed values.

#### Scenario: Two negotiations

- **WHEN** two clients negotiate
- **THEN** they get different connection IDs and different connection tokens

#### Scenario: Fixed source in a test

- **WHEN** a test gives a random source with fixed bytes
- **THEN** the negotiate response holds the connection ID and token that those bytes give

### Requirement: WebSocket transport

A WebSocket upgrade at the endpoint path SHALL start the transport. With an `id`
query value, the server MUST attach the connection that has that connection token.
A version 0 connection has no token, so for it the server MUST look up `id` as the
connection ID. Without `id`, the server MUST make a new connection. Each WebSocket
message MUST carry text that the hub protocol reads.

#### Scenario: Connect after negotiate

- **WHEN** a client negotiates and then opens a WebSocket with `?id=<connectionToken>`
- **THEN** the server attaches that connection and waits for the handshake

#### Scenario: Connect after negotiate version 0

- **WHEN** a client sends `POST /chat/negotiate` with no version and then opens a WebSocket with `?id=<connectionId>`
- **THEN** the server attaches that connection and waits for the handshake

#### Scenario: Connection ID of a version 1 connection

- **WHEN** a client negotiates version 1 and then opens a WebSocket with `?id=<connectionId>`
- **THEN** the server replies `404 Not Found`, because a version 1 connection accepts only its token

#### Scenario: Connect with no negotiate

- **WHEN** a client opens a WebSocket at `/chat` with no `id`
- **THEN** the server makes a new connection and waits for the handshake

#### Scenario: Unknown token

- **WHEN** a client opens a WebSocket with an `id` that no connection has
- **THEN** the server replies `404 Not Found`

#### Scenario: Second WebSocket for one connection

- **WHEN** a connection already has a WebSocket and another upgrade gives the same token
- **THEN** the server replies `409 Conflict`

### Requirement: Negotiated connections expire

A negotiated connection that gets no WebSocket within its negotiate timeout SHALL
be removed. The timeout MUST be a parsed time limit with a default of 15 seconds.

#### Scenario: WebSocket after the timeout

- **WHEN** a client negotiates and opens the WebSocket after the negotiate timeout
- **THEN** the server replies `404 Not Found`

### Requirement: Keep-alive

The server SHALL send a Ping when it sent no message for the keep-alive interval,
default 15 seconds. It MUST close a connection that sent no message for the client
timeout, default 30 seconds. Both MUST be parsed time limits, and the server MUST
measure them on a clock that tests can replace.

#### Scenario: Idle connection

- **WHEN** a connection sends and receives nothing for 15 seconds on the test clock
- **THEN** the server sends one Ping

#### Scenario: Silent client

- **WHEN** a client sends no message for 30 seconds on the test clock
- **THEN** the server closes the connection and the hub gets a disconnect with a timeout cause

### Requirement: Detailed errors are off by default

A Completion error and a Close error SHALL hold a short generic text when a hub
method fails with an unexpected error. The server MUST put the detailed error text
in them only when the program enables detailed errors.

#### Scenario: Unexpected failure with defaults

- **WHEN** a hub method raises an unexpected error and detailed errors are off
- **THEN** the Completion error does not hold the text of the raised error

#### Scenario: Unexpected failure with detailed errors

- **WHEN** the same method fails and detailed errors are on
- **THEN** the Completion error holds the text of the raised error

### Requirement: Server targets

The server SHALL run on native and on wasm under Moonrun, also when `moonx` starts
it with a policy that permits only the bind address of the server. The server MUST
NOT be available on js and wasm-gc.

#### Scenario: Server under moonx with a policy

- **WHEN** `moonx` starts a hub server program with a policy that permits a bind to `127.0.0.1:5000` and nothing else on the network
- **THEN** a stock SignalR client connects to the server and completes an invocation

#### Scenario: Bind refused by the policy

- **WHEN** the policy does not permit the bind address
- **THEN** the server start fails with an error that names the address

### Requirement: Graceful drain

When the server stops, it SHALL refuse new connections and invocations, and wait
for the open invocations until the drain time limit. It MUST then send a Close
message to each connection, end the connections and report how many invocations
it cancelled at the limit.

#### Scenario: Stop with an open invocation

- **WHEN** the server stops while one invocation runs and it completes before the drain time limit
- **THEN** the client gets the Completion and then a Close message

#### Scenario: Drain time limit

- **WHEN** an invocation still runs at the drain time limit
- **THEN** the server cancels the invocation, sends the Close message, ends the connection and reports one cancelled invocation

### Requirement: Message size limit

The server SHALL accept a hub message of at most the maximum receive size, default
32768 bytes, as ASP.NET Core SignalR does. A larger message MUST close the
connection with an error that names the limit. The limit MUST be a parsed value.

#### Scenario: Message at the limit

- **WHEN** a client sends one message of 32768 bytes and then one of 32769 bytes
- **THEN** the server reads the first, and closes the connection with an error that names the limit after the second

### Requirement: Handshake timeout

The server SHALL close a WebSocket that sends no complete handshake request within
the handshake timeout, default 15 seconds, measured on a clock that tests can
replace.

#### Scenario: No handshake

- **WHEN** a client opens a WebSocket and sends nothing for 15 seconds on the test clock
- **THEN** the server closes the WebSocket and makes no hub connection

### Requirement: Fallback for other paths

When the program gives a fallback, the server SHALL pass it each request for a path
that is not of the hub, with the method, the path, the query values and the headers,
and send its reply. The fallback MUST NOT get a request for the endpoint path or the
negotiate URL. A `CONNECT` request MUST get `405 Method Not Allowed`.

#### Scenario: A page and its hub

- **WHEN** the hub endpoint is `/chat`, the fallback gives a page for `/`, and a client requests `/` and then connects to `/chat` at the same address
- **THEN** the client gets the page with its headers, and its hub calls succeed

### Requirement: Reply of the fallback

A reply of the fallback SHALL be a parsed value with a status from 200 to 599, headers
and a full body. The server MUST set `Content-Length` itself, and it MUST send no body
for a `HEAD` request or with the statuses 204, 205 and 304.

#### Scenario: HEAD request

- **WHEN** a client sends `HEAD /` and then `GET /` on one TCP connection
- **THEN** the first reply has the length of the page and no body, and the second reply has the page

#### Scenario: Reply that is not valid

- **WHEN** a program makes a reply with the status 199, with a line break in a header value, or with the header `Content-Length`
- **THEN** the program gets a typed error that names the broken rule

### Requirement: Failure and drain of the fallback

An error in the fallback SHALL give `500 Internal Server Error` with no detail, and
the program MUST get the reason as an event with no token. A server that stops MUST
reply `503 Service Unavailable` to a new request for the fallback.

#### Scenario: Failure of the fallback

- **WHEN** the fallback raises an error whose text holds the access token of the request
- **THEN** the client gets `500` with no detail, and the event holds the reason with the token replaced

#### Scenario: Request during a drain

- **WHEN** the server waits for an open call during a stop, and a client requests a path of the fallback
- **THEN** the server replies `503 Service Unavailable` and does not call the fallback

### Requirement: Slow HTTP clients

A client that does not send the body of its request, or does not take the next 64 KiB
of a reply, in the handshake timeout SHALL lose its connection, so that it cannot hold
a place of the connection limit.

#### Scenario: Client that does not read a large page

- **WHEN** the connection limit is 1, a client requests a page of 64 MiB and reads nothing, and the handshake timeout ends
- **THEN** the server closes that connection, and the next client gets its page

#### Scenario: Client that does not send its body

- **WHEN** the connection limit is 1, and a client sends `Content-Length: 1000000` with no body
- **THEN** the server closes that connection after the handshake timeout, also when the admission check denies the request

### Requirement: Request admission

When the program gives an admission check, the server SHALL pass it each request
before routing, authentication and the WebSocket upgrade, for the hub and for other
paths. A denied request MUST get `403 Forbidden`. The reason MUST go to the program
as an event, and MUST NOT go to the client. The server MUST replace the bearer token
and the query values `access_token` and `id` in the reason.

#### Scenario: WebSocket from another origin

- **WHEN** the check denies the origin `https://other.example`, and a page of that origin opens a WebSocket to the hub
- **THEN** the server replies `403 Forbidden`, and no connection starts

#### Scenario: Repeated header

- **WHEN** a client sends the header `Origin` two times
- **THEN** the check gets one value with the two values and a comma, as a request value that a test makes with the same headers

#### Scenario: Secret in a reason

- **WHEN** the check denies a request with a bearer token and puts the header in the reason
- **THEN** the event holds the reason with the token replaced

#### Scenario: Denial before authentication

- **WHEN** the check denies a request to the negotiate URL
- **THEN** the server replies `403 Forbidden` and does not call the authenticator

#### Scenario: Denial of a page

- **WHEN** the check denies a request for a path of the fallback
- **THEN** the server replies `403 Forbidden` and does not call the fallback

### Requirement: Message nesting depth limit

The server SHALL accept a hub message whose JSON nesting depth is at most `max_message_depth`, default 64 levels counted from the message root, as ASP.NET Core SignalR does. A deeper message MUST close that connection with a Close error that names the limit while other connections continue normally. The limit MUST be a parsed value (`DepthLimit`).

#### Scenario: Deep frame closes one connection without stopping the server

- **WHEN** one authenticated client sends a frame with 16000 nested arrays inside the default 32768-byte size limit
- **THEN** the server closes that connection with an error that names the 64-level limit, and a second client on the same server still completes invocations

#### Scenario: Custom server depth limit

- **WHEN** a server configures `max_message_depth` to 8 levels and receives a message at depth 8 and then one at depth 9
- **THEN** the server handles the first message and closes the connection after the second with an error that names 8
