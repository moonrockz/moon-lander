# signalr-server Specification Delta

## MODIFIED Requirements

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

## ADDED Requirements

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
