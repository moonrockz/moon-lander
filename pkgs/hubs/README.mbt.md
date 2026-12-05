# SignalR hubs

Package: `moonrockz/moon-lander-hubs`

Typed SignalR hubs for Moon-Lander: the handlers of a contract, the addressing of
connections, groups and users, and a hub server inside a host. The clients are
the stock SignalR clients (`@microsoft/signalr`, .NET) and
[`moonrockz/signalr/client`](../signalr/client/README.mbt.md).

New to hubs? Build a chat with [the SignalR guides](../../docs/guides/signalr/index.md).
This page is the reference.

The wire protocol, the codecs and the server are in
[`moonrockz/signalr`](../signalr/README.mbt.md), which imports no Moon-Lander
module. This module adds the framework part. It is not affiliated with Microsoft.

```text
client --sendMessage--> server session --> handler --> Target::OthersInGroup(room)
                                                            |
                                     groups actor: members of the room
                                                            |
other client <--receiveMessage-- outgoing queue of each member
```

| Package | Targets | Contents |
| --- | --- | --- |
| `moonrockz/moon-lander-hubs` | wasm, wasm-gc, js, native | Handler binding, `Target`, `HubContext`, `Membership`, `Recorder` |
| `moonrockz/moon-lander-hubs/runtime` | native, wasm | `HubRuntime`: the groups actor and the link to a server |
| `moonrockz/moon-lander-hubs/hosting` | native, wasm | `hub_service`: a hub server in a host |

## A chat hub

The contract holds the typed methods of both directions. The handlers get typed
arguments, not JSON:

```mbt check
///|
let post : @signalr.HubMethod[(String, String), Unit] = @signalr.HubMethod::call(
  @signalr.MethodName::parse("post") catch {
    _ => panic()
  },
  @signalr.args2(@signalr.string(), @signalr.string()),
  @signalr.unit(),
)

///|
let enter : @signalr.HubMethod[String, Unit] = @signalr.HubMethod::call(
  @signalr.MethodName::parse("enter") catch {
    _ => panic()
  },
  @signalr.args1(@signalr.string()),
  @signalr.unit(),
)

///|
let posted : @signalr.ClientMethod[(String, String)] = @signalr.ClientMethod::new(
  @signalr.MethodName::parse("posted") catch {
    _ => panic()
  },
  @signalr.args2(@signalr.string(), @signalr.string()),
)

///|
fn chat_room_hub() -> @hubs.Hub raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("chat"))
    .server(post)
    .server(enter)
    .client(posted)
  @hubs.bind(contract)
  .on(enter, (context, room) => {
    context
    .groups()
    .add(context.connection_id(), @signalr.GroupName::parse(room))
  })
  .on(
    post,
    (context, arguments) => {
      let (room, text) = arguments
      guard context.user_id() is Some(user) else {
        raise @signalr.HubError("sign in first")
      }
      context
      .clients()
      .others_in_group(@signalr.GroupName::parse(room))
      .send(posted, (user.to_string(), text))
    },
    policy=identity => identity.user_id() is Some(_),
  )
  .build()
}

///|
test "each hub method has a handler" {
  assert_eq(chat_room_hub().contract().hub_methods().length(), 2)
}
```

`build` raises `BindError::MissingHandlers` with each hub method that has no
handler, so a hub with a gap does not start.

## Test a handler

A `Recorder` gives a context that records the targets, the calls and the group
changes. The test has no connection and no actor:

```moonbit notest
///|
async test "a post goes to the others in the room" {
  let recorder = @hubs.Recorder::new()
  let context = recorder.context(
    @signalr.ConnectionId::parse("A"),
    identity=@signalr.Identity::user(@signalr.UserId::parse("ana")),
  )
  chat_room_hub().invoke(context, call_of("post", ["room1", "hi"])) |> ignore
  assert_eq(recorder.sent()[0].target, OthersInGroup(room1, a))
}
```

`Recorder::new(results=...)` gives the replies of a client to
`clients().caller().invoke(...)`. The pure value `Membership` resolves a target
to its connections, so a test also checks the addressing with no event loop.

## Addressing

| Call | Target |
| --- | --- |
| `clients().all()` | Each connection |
| `clients().caller()` | The connection of the current call; it also has `invoke` for a typed result |
| `clients().others()` | Each connection except the caller |
| `clients().client(id)`, `.any().clients(ids)` | These connections |
| `clients().any().all_except(ids)` | Each connection except these |
| `clients().group(g)`, `.any().groups(gs)` | The connections of one or more groups |
| `clients().any().group_except(g, ids)`, `.others_in_group(g)` | A group except some connections, or except the caller |
| `clients().user(u)`, `.any().users(us)` | Each connection of one or more users |

A connection gets one call one time, also when it is in two of the groups. It
leaves its groups when it ends. A reconnect is a new connection with no groups.

## Order, limits and errors

- The connect handler runs before the first hub method of a connection, and the
  disconnect handler runs one time after the connection ended, with the cause.
- The calls of one connection run in the order of arrival, one at a time. A stream to the
  client frees its place when it starts.
  `ServerOptions` sets a higher limit with `parallel_calls`.
- Each connection has a bounded queue of outgoing calls. When it is full, the hub
  ends that connection with the cause `SlowClient` and goes on with the others.
- A handler that raises `HubError` sends its text to the caller. Another error
  sends a generic text, unless `detailed_errors` is on.
- Arguments that do not decode give an error with the method and the argument,
  and the handler does not run.

## Run a hub

[`moonrockz/moon-lander-hubs/hosting`](hosting/README.mbt.md) runs a hub server in
a host, with an authenticator, method policies and a graceful stop. A program with
no host uses `HubRuntime::start` and `HubRuntime::service` of the `runtime`
package with a `Server` of `moonrockz/signalr/server`.
