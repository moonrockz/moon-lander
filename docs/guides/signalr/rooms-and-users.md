---
title: Rooms and users
summary: Send to a room, to one user, to everyone, and ask one client a question.
order: 4
---
# Rooms and users

A handler picks who gets a message. It asks `context.clients()` for a target and sends to
it.

```moonbit notest
  .on(post, (context, message) => {
    let (room, _) = message
    context.clients().others_in_group(room).send(posted, message)
  })
```

## Pick a target

| Who | Code |
| --- | --- |
| Everyone | `clients().all()` |
| Everyone but the caller | `clients().others()` |
| Only the caller | `clients().caller()` |
| A room | `clients().group(room)` |
| A room but not the caller | `clients().others_in_group(room)` |
| A person, on each of their devices | `clients().user(user)` |
| One connection | `clients().client(id)` |

For more than one room, user or connection, use `clients().any()`, for example
`clients().any().groups([lobby, staff])`. A connection that is in both rooms gets the
message one time.

## Make a room

A room is a group. It starts when the first connection enters and ends when the last one
leaves. You do not create it.

First the contract. The codec `room` changes the text of a client into a `GroupName`, so a
bad name never reaches your handler:

```moonbit notest
pub let room : @signalr.Codec[@signalr.GroupName] = @signalr.string().parse(
  @signalr.GroupName::parse,
  room => room.to_string(),
)

pub let enter_room : @signalr.HubMethod[@signalr.GroupName, Unit] = @signalr.HubMethod::call(
  name("enterRoom"),
  @signalr.args1(room),
  @signalr.unit(),
)
```

Then the handler:

```moonbit notest
  .on(enter_room, (context, room) => {
    context.groups().add(context.connection_id(), room)
  })
```

In a browser:

```javascript
connection.on("posted", (room, text) => console.log(room, text));
await connection.start();
await connection.invoke("enterRoom", "lobby");
await connection.invoke("post", "lobby", "hi");
```

> [!IMPORTANT]
> A group belongs to connections, not to people. When Ana opens a second tab, that tab
> must enter the room too. After a reconnect, the client must enter again.

## Send to a person

`clients().user(user)` needs a user ID, which comes from [sign-in](sign-in.md). It reaches
each open connection of that user. A user with no connection gets nothing, and the hub keeps no
message for later. Store messages in your own database when people must see them later.

## Ask one client a question

A hub can call a client and wait for the answer. Declare a `ClientCall` with the types of the
question and the answer, and add it to the contract with `client_call`:

```moonbit notest
pub let confirm : @signalr.ClientCall[String, Bool] = @signalr.ClientCall::new(
  name("confirm"),
  @signalr.args1(@signalr.string()),
  @signalr.bool(),
)
```

```moonbit notest
  .on(leave_room, (context, room) => {
    guard context.clients().caller().invoke(confirm, "Leave \{room}?") else {
      raise @signalr.HubError("you stayed")
    }
    context.groups().remove(context.connection_id(), room)
  })
```

The client returns the answer from its handler:

```javascript
connection.on("confirm", (question) => window.confirm(question));
```

A MoonBit client uses `on_call`:

```moonbit notest
  connection.on_call(confirm, question => {
    println(question)
    true
  })
```

While the hub waits for the answer, it starts no other call of that connection. So the
handler of the client must not wait for the hub: each side would wait for the other.

## Send from outside a handler

A timer or a queue reader has no caller. Take the hub from the `started` function of
`hub_service`, keep it, and send with its `clients()`:

```moonbit notest
pub async fn announce(hub : @hubs_hosting.HostedHub, text : String) -> Unit {
  let lobby = @signalr.GroupName::parse("lobby")
  hub.clients().group(lobby).send(posted, (lobby, text))
}
```

## Next

[Test a hub](testing.md) shows how to check that a message goes to the right people, with
no network.
