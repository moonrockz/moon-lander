# signalr-compatibility Specification

## Purpose

Prove that the Moon-Lander SignalR server and client work with the official
SignalR clients and servers of .NET 10 and .NET 11. One list of scenarios runs on
each supported pair, so a compatibility claim always has a test behind it.

```text
                     | our server   | our server     | ASP.NET   | ASP.NET
                     | native       | wasm (moonx)   | .NET 10   | .NET 11
---------------------+--------------+----------------+-----------+---------
our client native    |      x       |       x        |     x     |    x
our client js        |      x       |       x        |     x     |    x
.NET 10 client       |      x       |       x        |     -     |    -
.NET 11 client       |      x       |       x        |     -     |    -
@microsoft/signalr   |      x       |       x        |     -     |    -
  10.x and 11.x      |              |                |           |
```

## Requirements

### Requirement: Compatibility baseline

The Moon-Lander server and client SHALL work with SignalR of .NET 10 and of .NET 11.
A feature that only .NET 11 has MUST be used toward a .NET peer only when the peer
is version 11 or later.

#### Scenario: .NET 10 client and our server

- **WHEN** a .NET 10 client runs the scenario list against our server
- **THEN** every scenario that .NET 10 supports passes

#### Scenario: Regular cancel toward .NET 10

- **WHEN** our client runs the regular-cancel scenario against the ASP.NET .NET 10 hub
- **THEN** the scenario is not run for that pair and the report says that .NET 10 does not support it

### Requirement: One scenario list

The compatibility suite SHALL describe each scenario one time, as data, with the
lowest .NET version that it needs. Each scenario MUST run on every pair of a
Moon-Lander side and a supported partner. A pair MUST run every scenario that both
sides support.

#### Scenario: Scenario set

- **WHEN** the suite lists its scenarios
- **THEN** the list holds invoke with a result, non-blocking send, server stream, upload stream, stream cancel, regular cancel, others, group, others in group, user, invalid arguments, unknown method, Close with a reconnect hint and keep-alive timeout

#### Scenario: Missing pair

- **WHEN** a pair of the matrix runs no scenario
- **THEN** the suite fails and names the pair

### Requirement: Real peers

The partners SHALL be real SignalR software: an ASP.NET Core hub and a .NET client
built for `net10.0` and `net11.0`, and `@microsoft/signalr` 10.x and 11.x run in
Node.js and Bun. Each .NET build MUST run on its own .NET runtime, with no roll
forward to a later runtime.

#### Scenario: .NET 10 build

- **WHEN** the suite runs the `net10.0` hub
- **THEN** the process runs on a .NET 10 runtime

### Requirement: Payload compatibility

The scenario list SHALL hold typed payloads: a record with camelCase properties, an
enum, bytes, a timestamp, a 64-bit integer in the safe range and a nested array.
Each payload MUST be equal after it goes from one side to the other and back.

#### Scenario: Record to a .NET client

- **WHEN** our server sends a record to a .NET 11 client and the client echoes it
- **THEN** the echoed record equals the sent record

### Requirement: Compatibility task

The suite SHALL run through `mise run check:signalr`. The task MUST fail with a
nonzero exit code when a scenario fails, and the failure MUST name the pair and the
scenario. CI MUST run the task.

#### Scenario: One failed scenario

- **WHEN** the group scenario fails for the pair .NET 11 client and our wasm server
- **THEN** `mise run check:signalr` exits with a nonzero code and names that pair and that scenario

### Requirement: Pinned .NET toolchain

The .NET SDKs 11.0.100 and 10.0.403 SHALL be pinned in `.config/mise/config.toml`,
and a `global.json` MUST pin SDK 11.0.100 for the fixtures. The fixtures MUST NOT
publish.

#### Scenario: SDK drift

- **WHEN** `global.json` names another SDK than the mise pin
- **THEN** `mise run check:signalr` fails and names both versions
