# moonrockz/signalr

Wire compatibility with the ASP.NET Core SignalR hub protocol for MoonBit. A
MoonBit program can talk to SignalR clients and servers in .NET, browsers, Node.js
and Bun, and they can talk to it.

This library is not affiliated with Microsoft. ASP.NET Core and SignalR are
products of Microsoft.

The module imports no Moon-Lander module. The framework integration (addressing,
groups, connection actors and a hosted service) is in the optional module
`moonrockz/moon-lander-hubs`.

| Package | Targets | Contents |
| --- | --- | --- |
| `moonrockz/signalr` | wasm, wasm-gc, js, native | Domain types, `HubValue`, `Codec[T]`, hub messages, JSON reader and writer, framing, handshake, negotiate payloads, the protocol state machine, `HubMethod`, `ClientMethod`, `HubContract` |

The server and the client packages come in later releases.

## Domain types

Each identifier of the protocol is a type with a smart constructor. A parse
failure raises `IdentifierError::InvalidIdentifier` with the kind, the text and
the broken rule, so a caller can match the rule:

| Type | Rules |
| --- | --- |
| `HubName` | ASCII letter first, then letters, digits, `-` and `_`; 1 to 128 characters |
| `MethodName` | 1 to 128 characters, no control or space characters |
| `InvocationId`, `StreamId` | 1 to 128 characters, no control characters |
| `ConnectionId`, `ConnectionToken` | 1 to 256 characters, no control or space characters |
| `UserId`, `GroupName` | 1 to 256 characters, no control characters |
| `EndpointPath` | `/` first, nonempty segments of ASCII letters, digits, `-`, `.`, `_` and `~` |

```mbt check
///|
test "parse identifiers and match a failure by its rule" {
  let path = @signalr.EndpointPath::parse("/chat")
  assert_eq(path.negotiate(), "/chat/negotiate")
  let rule = try {
    ignore(@signalr.EndpointPath::parse("chat"))
    None
  } catch {
    InvalidIdentifier(rule~, ..) => Some(rule)
  }
  assert_true(rule is Some(NoLeadingSlash))
}
```

A `ConnectionToken` never shows its text. `Show`, `Debug` and parse errors write
`[REDACTED]`. Only the transport request that needs the token reads it with
`expose`:

```mbt check
///|
test "a connection token is redacted" {
  let token = @signalr.ConnectionToken::parse("x7Kq2")
  assert_eq("token \{token}", "token [REDACTED]")
  assert_eq(token.expose(), "x7Kq2")
}
```

## Payload values

Arguments, stream items and results pass through `HubValue`, a tree that each
hub protocol encoding can write completely: null, boolean, 64-bit integers,
finite doubles, strings, bytes, timestamps, arrays and maps. A `HubMap` keeps
its keys in the order in which they were added, and each key comes one time:

```mbt check
///|
test "a map keeps its key order and rejects a duplicate key" {
  let map = @signalr.HubMap::empty().add("b", Int(1L)).add("a", Int(2L))
  assert_eq(map.keys(), ["b", "a"])
  let duplicate = try {
    ignore(map.add("b", Null))
    false
  } catch {
    DuplicateKey(key~) => key == "b"
    _ => false
  }
  assert_true(duplicate)
}
```

A `Timestamp` is an instant in UTC with a precision of 100 nanoseconds, in the
range of .NET `DateTime`. It reads RFC 3339 text with `Z` or an offset, and it
writes UTC text.

## Codecs

A `Codec[T]` encodes a value of `T` to a `HubValue` and decodes it back. Build
codecs from the scalar codecs and the combinators. The defaults match the
System.Text.Json settings that ASP.NET Core SignalR uses:

| Value | Default | Explicit choice |
| --- | --- | --- |
| Record property names | camelCase (`user_name` gives `userName`) | `field(..., property="name")` |
| Enums | numbers (`enumeration`, `enum_numbers`) | text (`enum_names`) |
| Bytes | Base64 text in JSON | |
| Timestamps | ISO 8601 text in JSON | |
| 64-bit integers | numbers from -(2^53 - 1) to 2^53 - 1 (`int64`, `uint64`) | text (`int64_as_text`, `uint64_as_text`) |

Decode reads record property names with no regard to case, ignores properties
that it does not know, and gives `None` for a missing `option` property.

### Domain types in payloads

`Codec::parse` runs the smart constructor of a domain type, so decoding is the
one place where raw input becomes a domain value. An error of the constructor
becomes `CodecError::Rejected` with the path of the value and that error:

```mbt check
///|
test "decode a domain type through its smart constructor" {
  let user : @signalr.Codec[@signalr.UserId] = @signalr.string().parse(
    @signalr.UserId::parse,
    id => id.to_string(),
  )
  let args = @signalr.tuple2(user, @signalr.string())
  let (id, text) = args.decode(
    @signalr.HubValue::array([String("ana"), String("hi")]),
  )
  assert_eq(id.to_string(), "ana")
  assert_eq(text, "hi")
  let path = try {
    ignore(
      args.decode(
        @signalr.HubValue::array([String(""), String("hi")]),
        path=@signalr.Path::named("arguments"),
      ),
    )
    ""
  } catch {
    Rejected(path~, ..) => path.to_string()
    _ => "other error"
  }
  assert_eq(path, "arguments[0]")
}
```

### Records

A record codec takes the constructor and one `field` for each property. The
constructor can be a smart constructor that raises:

```mbt check
///|
struct Reading {
  sensor_name : String
  level : Int32
  taken_at : @signalr.Timestamp
}

///|
test "a record codec writes camelCase properties" {
  let codec = @signalr.record3(
    (sensor_name, level, taken_at) => { sensor_name, level, taken_at, },
    @signalr.field("sensor_name", @signalr.string(), r => r.sensor_name),
    @signalr.field("level", @signalr.int(), r => r.level),
    @signalr.field("taken_at", @signalr.timestamp(), r => r.taken_at),
  )
  let reading = {
    sensor_name: "north",
    level: 3,
    taken_at: @signalr.Timestamp::parse("2026-12-01T10:15:00Z"),
  }
  guard codec.encode(reading) is Map(map) else { fail("expected an object") }
  assert_eq(map.keys(), ["sensorName", "level", "takenAt"])
  let back = codec.decode(Map(map))
  assert_eq(back.sensor_name, "north")
  assert_eq(back.level, 3)
}
```

### Safe integers

JavaScript numbers hold integers exactly only up to 2^53 - 1. The default 64-bit
codecs reject a larger value when they encode or decode. Select the text codec
for the full range:

```mbt check
///|
test "64-bit integers stay in the safe range unless they are text" {
  let outside = try {
    ignore(@signalr.int64().encode(9007199254740992L))
    ""
  } catch {
    IntegerOutOfRange(min~, max~, ..) => "\{min} to \{max}"
    _ => "other error"
  }
  assert_eq(outside, "-9007199254740991 to 9007199254740991")
  assert_eq(
    @signalr.int64_as_text().encode(9007199254740992L),
    String("9007199254740992"),
  )
}
```

An integer codec does not round: it rejects a number with a fraction, and it
reads `1e2` as 100.

## Protocol core

The protocol core does no I/O. A `ProtocolState` takes one input (the text of
a transport frame, or a local call) and gives the next state and a list of
outputs: text to send, a call for the hub, a stream item or a Completion for a
waiting caller, or a close. The server, the client and the tests run the same
state machine.

```text
        text in              local call / cancel / item / completion
           |                            |
           v                            v
   +--------------------------------------------+
   |  ProtocolState  (framing buffer, handshake, |
   |  open calls, open streams, used IDs)        |
   +--------------------------------------------+
           |            |             |
       Send(text)   Dispatch(call)  Completed / ItemReceived / Closed
```

The state machine applies the invocation rules. A peer that breaks one gets a
Close message that names the fault, and the connection ends. Examples: an
invocation ID that is in use, a Completion for an unknown ID, a result after
stream items, or an ID with more than 128 characters. A program fault, such as
a stream item for a call that is not a stream, raises `UsageError`.

### A typed contract

A `HubContract` holds the hub methods that clients call and the client methods
that the hub calls. `args0` to `args4` give the positional arguments of a
method; a call with another number of arguments fails with both numbers. Method
names are unique in each direction and case-sensitive. `check_call` gives the
method of a call, or the ASP.NET Core error text for an unknown method or a
call of the wrong kind.

### An exchange with no socket

A `MemoryPair` connects a client state machine to a server state machine in
memory. This example runs the handshake, one invocation and its result on all
four targets with no event loop:

```mbt check
///|
test "invoke a hub method through the in-memory pair" {
  let add : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("add"),
    @signalr.args2(@signalr.int(), @signalr.int()),
    @signalr.int(),
  )
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("calc")).server(
    add,
  )
  let (pair, _) = @signalr.MemoryPair::connect()
  // The client calls add(2, 3).
  let (pair, _, events) = pair.client_call(
    Blocking,
    add.name(),
    add.arguments().encode((2, 3)),
  )
  guard events is [{ role: Server, output: Dispatch(call), }] else {
    fail("expected one call on the server")
  }
  guard contract.check_call(call) is Ok(_) else {
    fail("expected a known method")
  }
  guard call.invocation_id is Some(id) else { fail("expected an ID") }
  // The hub decodes the arguments and sends the result.
  let (a, b) = add.arguments().decode(call.arguments)
  let (_, events) = pair.on_server(state => {
    state.complete(id, Result(add.result().encode(a + b)))
  })
  guard events is [{ role: Client, output: Completed(_, Result(value)), }] else {
    fail("expected the result on the client")
  }
  assert_eq(add.result().decode(value), 5)
}
```

### Messages, handshake and negotiate

`HubMessage::parse` reads the seven message types of the JSON hub protocol
strictly: a missing required field, a field of the wrong type and an unknown
field are errors. `headers` is accepted on each type except Ping.
`HubMessage::to_frame` writes the text with the record separator `0x1E`.
`FrameBuffer` cuts frames into messages and keeps an incomplete message until
the rest arrives.

`HandshakeRequest`, `HandshakeResponse` and `NegotiateResponse` read and write
the handshake and the negotiate payloads. The negotiate reader ignores
properties that it does not know. A negotiate response of version 1 holds a
`ConnectionToken`; version 0 has no token, so a client connects with the
connection ID. The debug view of a negotiate result never shows the token.
