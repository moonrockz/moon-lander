# signalr-hubs Specification

## Purpose

Define a hub in typed MoonBit code and run it in a Moon-Lander program: the hub
methods that clients call, the client methods that the hub calls, the addressing
of connections and groups, and the life of each connection inside a host.

```text
contract chat
  server: sendMessage(RoomName, UserName, Text) -> Unit
          joinRoom(RoomName) -> Unit
  client: receiveMessage(UserName, Text)

sendMessage handler:  clients.others_in_group(room).send(receiveMessage, (user, text))
```

## Requirements

### Requirement: Typed hub contract

A hub contract SHALL have a hub name, hub methods and client methods. Each method
MUST have a method name, a codec for its arguments and, for a hub method, a codec
for its result or its stream items. Method names MUST be unique in each direction
and are case-sensitive.

#### Scenario: Duplicate hub method

- **WHEN** a program adds two hub methods with the name `sendMessage` to one contract
- **THEN** the contract builder raises a typed error that names `sendMessage`

#### Scenario: Names differ only in case

- **WHEN** a contract has the hub methods `send` and `Send`
- **THEN** the contract accepts both as different methods

#### Scenario: Invalid method name

- **WHEN** a program parses an empty text as a method name
- **THEN** the parse raises a typed error that names the empty text

### Requirement: Complete handler binding

A hub SHALL be made from a contract and one handler for each hub method. Making a
hub MUST fail with a typed error that names each hub method that has no handler.
A handler MUST get typed arguments and a hub context, and its result type MUST be
the result type of its method.

#### Scenario: Missing handler

- **WHEN** a contract has `sendMessage` and `joinRoom` and the program binds only `sendMessage`
- **THEN** making the hub raises an error that names `joinRoom`

#### Scenario: Typed call

- **WHEN** a client invokes `sendMessage` with `["room1","ana","hi"]`
- **THEN** the handler gets a room name, a user name and a text value, not JSON

### Requirement: Invalid arguments

When the arguments of an invocation do not decode, the hub SHALL NOT run the
handler and MUST complete the invocation with an error that names the method and
the failed argument. The connection MUST stay open.

#### Scenario: Wrong argument type

- **WHEN** a client invokes `sendMessage` with `[1,"ana","hi"]`
- **THEN** the client gets a Completion error that names `sendMessage` and argument 0, and the connection stays open

#### Scenario: Unknown method

- **WHEN** a client invokes `sendMesage`
- **THEN** the client gets a Completion error that names `sendMesage`, and the connection stays open

### Requirement: Addressing

A handler SHALL send client method invocations to these targets: all connections,
the caller, the others, one or more connection IDs, all except some connection
IDs, one or more groups, a group except some connection IDs, the others in a group,
and one or more users. A target MUST be a value that tests can inspect.

#### Scenario: Others

- **WHEN** connections A, B and C are open and A calls a method that sends to the others
- **THEN** B and C get the client invocation and A does not

#### Scenario: Others in a group

- **WHEN** A and B are in the group `room1`, C is not, and A sends to the others in `room1`
- **THEN** only B gets the client invocation

#### Scenario: User

- **WHEN** the user `ana` has two open connections and a handler sends to the user `ana`
- **THEN** both connections get the client invocation

#### Scenario: Target as a value

- **WHEN** a unit test runs a handler with a recording hub context
- **THEN** the test reads the target and the client invocation that the handler sent, with no connection open

### Requirement: Groups

A handler SHALL add a connection to a group and remove it from a group by group
name. A group MUST exist while it has a member. A connection MUST leave all its
groups when it disconnects. Group membership MUST NOT continue after a reconnect,
because a reconnect is a new connection.

#### Scenario: Leave on disconnect

- **WHEN** connection A is in `room1` and disconnects
- **THEN** a send to `room1` does not go to A

#### Scenario: Remove from a group that the connection is not in

- **WHEN** a handler removes A from `room2` and A is not in `room2`
- **THEN** the call has no effect and raises no error

### Requirement: Calls to one client with a result

A handler SHALL invoke a client method on one connection and wait for its typed
result. The wait MUST end with the result, with an error from the client, or with
a disconnect error when the connection ends first.

#### Scenario: Client gives a result

- **WHEN** a handler asks the caller for `confirm` and the client handler returns true
- **THEN** the handler gets true

#### Scenario: Client disconnects

- **WHEN** the client disconnects before it replies
- **THEN** the handler gets a disconnect error

### Requirement: Connection lifecycle

A hub SHALL run its connect handler after the handshake and before the first hub
method of a connection. It MUST run its disconnect handler one time after the
connection ends, with the cause: a client close, a server close, a timeout, a
protocol error or a server stop.

#### Scenario: Order of handlers

- **WHEN** a client connects, invokes `sendMessage` and closes
- **THEN** the hub runs the connect handler, then `sendMessage`, then the disconnect handler with the cause client close

### Requirement: Order of messages for one connection

The hub SHALL run the hub method invocations of one connection in the order of
arrival, one at a time, unless the program sets a higher limit for parallel
invocations for each connection. The client invocations to one connection MUST
arrive in the order in which the hub sent them.

#### Scenario: Default order

- **WHEN** one client sends the invocations 1 and 2 and the handler for 1 waits
- **THEN** the handler for 2 starts after the handler for 1 completes

### Requirement: Slow connections

Each connection SHALL have a bounded queue of outgoing messages. When the queue of
a connection is full, the hub MUST close that connection with an error and MUST NOT
slow the sends to other connections.

#### Scenario: One slow client

- **WHEN** a send to all connections finds that the queue of connection B is full
- **THEN** connection B closes with an error, and connections A and C get the message

### Requirement: Hosted hub server

A program SHALL run a hub server as a hosted service of a Moon-Lander host. The
service MUST start the server in the start phase, and MUST run the graceful drain
in the stop phase within the shutdown time limit of the host.

#### Scenario: Stop request

- **WHEN** the host gets a stop request while two clients are connected
- **THEN** each client gets a Close message, the disconnect handler runs for each, and the host stops with its normal stop reason

#### Scenario: Port in use

- **WHEN** the bind address of the server is in use at start
- **THEN** the host start fails with a host error that names the hub service and the address

### Requirement: Hub errors for clients

A handler SHALL raise a hub error with a message for the client. The client MUST
get that message in the Completion error also when detailed errors are off. Any
other error from a handler MUST give the generic text of the server.

#### Scenario: Expected refusal

- **WHEN** a handler raises a hub error with the message `room is full`
- **THEN** the client gets a Completion error that holds `room is full`, with detailed errors off

#### Scenario: Unexpected failure

- **WHEN** a handler raises another error with detailed errors off
- **THEN** the client gets a Completion error with the generic text that names the method and not the raised error
