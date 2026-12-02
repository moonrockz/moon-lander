# signalr-authentication Specification

## Purpose

Let a program decide who a SignalR connection belongs to, and which hub methods
that identity can call, without a built-in identity provider. The program gives an
authenticator; the hub uses the identity for user addressing and method policies.

```text
token (bearer header, or access_token in the query)
  -> authenticator (program code) -> Identity { user ID, claims } or refusal
  -> connection identity -> Clients.User(id), method policies
```

## Requirements

### Requirement: Credentials from the request

The server SHALL read the access token from the `Authorization: Bearer` header of
the negotiate and transport requests, and from the `access_token` query value when
the header is absent. When both are present, the header MUST win. The token MUST be
a value whose text appears only in the authenticator.

#### Scenario: Token in the query

- **WHEN** a WebSocket request has `?access_token=abc` and no header
- **THEN** the authenticator gets the token `abc`

#### Scenario: Header and query

- **WHEN** a request has the header token `h` and the query token `q`
- **THEN** the authenticator gets the token `h`

### Requirement: Injected authenticator

A hub server SHALL accept an authenticator that the program gives. For each new
connection the authenticator MUST get the credentials and give an identity or a
refusal. A refusal MUST give `401 Unauthorized` on negotiate and on a WebSocket
with no negotiate. With no authenticator, each connection MUST be anonymous.

#### Scenario: Refused token

- **WHEN** the authenticator refuses the token of a negotiate request
- **THEN** the server replies `401 Unauthorized` and makes no connection

#### Scenario: No authenticator

- **WHEN** a server has no authenticator and a client connects
- **THEN** the connection is anonymous and has no user ID

### Requirement: Identity and user ID

An identity SHALL hold an optional user ID and the claims that the authenticator
gives. A user ID MUST be a parsed value with a smart constructor. Sends to a user
MUST reach each open connection whose identity has that user ID.

#### Scenario: Two connections of one user

- **WHEN** two connections have identities with the user ID `ana`
- **THEN** a send to the user `ana` reaches both

#### Scenario: Empty user ID

- **WHEN** an authenticator parses an empty text as a user ID
- **THEN** the parse raises a typed error that names the empty text

### Requirement: Method policies

A hub method binding SHALL accept an authorization policy that gets the identity of
the caller. When the policy refuses, the hub MUST NOT run the handler and MUST
complete the invocation with an error that says the call is not authorized. A hub
MUST also accept one policy that applies to every connection.

#### Scenario: Refused method

- **WHEN** an anonymous caller invokes a method whose policy needs a user ID
- **THEN** the caller gets a Completion error that says the call is not authorized, and the handler does not run

#### Scenario: Hub policy refuses the connection

- **WHEN** the hub policy refuses an identity
- **THEN** the server replies `403 Forbidden` and makes no connection

### Requirement: Token redaction

The server and the client SHALL NOT write an access token or a connection token to
a log, an error text or a debug representation. A request URL in a log MUST show
`access_token` and `id` with the value `[REDACTED]`.

#### Scenario: Request log

- **WHEN** the server logs the request `/chat?id=t1&access_token=abc`
- **THEN** the log line shows `/chat?id=[REDACTED]&access_token=[REDACTED]`

#### Scenario: Authenticator error

- **WHEN** an authenticator refuses a token and the server logs the refusal
- **THEN** the log line does not hold the token text
