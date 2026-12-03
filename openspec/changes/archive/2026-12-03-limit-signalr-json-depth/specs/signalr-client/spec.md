## ADDED Requirements

### Requirement: Client message depth and size limits

A client SHALL enforce `max_message_depth` (default 64 levels) on negotiate responses, handshake responses and hub messages received from the server. `ClientOptions` SHALL also accept an optional `max_message_size` limit (default unlimited) for received frames. When a received frame exceeds either limit, the client MUST close the connection with a protocol error that names the limit.

#### Scenario: Deep negotiate or hub message closes the client connection

- **WHEN** a server sends a Completion or Invocation deeper than 64 levels to a client with default options
- **THEN** the client closes the connection without a stack overflow and reports a protocol error that names the 64-level limit

#### Scenario: Optional client message size limit

- **WHEN** a client sets `max_message_size` and receives a frame larger than that limit
- **THEN** the client closes the connection and reports a protocol error that names the byte limit
