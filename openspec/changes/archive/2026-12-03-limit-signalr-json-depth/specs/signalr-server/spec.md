## ADDED Requirements

### Requirement: Message nesting depth limit

The server SHALL accept a hub message whose JSON nesting depth is at most `max_message_depth`, default 64 levels counted from the message root, as ASP.NET Core SignalR does. A deeper message MUST close that connection with a Close error that names the limit while other connections continue normally. The limit MUST be a parsed value (`DepthLimit`).

#### Scenario: Deep frame closes one connection without stopping the server

- **WHEN** one authenticated client sends a frame with 16000 nested arrays inside the default 32768-byte size limit
- **THEN** the server closes that connection with an error that names the 64-level limit, and a second client on the same server still completes invocations

#### Scenario: Custom server depth limit

- **WHEN** a server configures `max_message_depth` to 8 levels and receives a message at depth 8 and then one at depth 9
- **THEN** the server handles the first message and closes the connection after the second with an error that names 8
