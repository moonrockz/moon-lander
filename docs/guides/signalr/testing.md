---
title: Test a hub
summary: Run a handler in a unit test and read what it sent, with no network and no waiting.
order: 8
---
# Test a hub

You do not need a server to test a hub. A `Recorder` stands in for the connections. It keeps each
message and each group change, and your test reads them.

The tests here check the room hub of [Rooms and users](rooms-and-users.md). An async test needs
`moonbitlang/core/async` in the imports of the package.

## Build a call

A small helper makes the call that a client would send:

```moonbit notest
fn call(
  target : String,
  arguments : Array[@signalr.HubValue],
) -> @signalr.Call raise {
  {
    invocation_id: Some(@signalr.InvocationId::parse("1")),
    kind: Single,
    target: @signalr.MethodName::parse(target),
    arguments: ReadOnlyArray::from_array(arguments),
    stream_ids: [],
    headers: @signalr.Headers::empty(),
  }
}
```

## Who got the message?

```moonbit notest
async test "a post goes to the others in the room" {
  let recorder = @hubs.Recorder::new()
  let ana = @signalr.ConnectionId::parse("ana-1")
  let lobby = @signalr.GroupName::parse("lobby")

  room_hub().invoke(
    recorder.context(ana),
    call("post", [String("lobby"), String("hi")]),
  )
  |> ignore

  assert_eq(recorder.sent(), [
    {
      target: OthersInGroup(lobby, ana),
      method_: posted.name(),
      arguments: [String("lobby"), String("hi")],
    },
  ])
}
```

The call goes through the real codecs and the real policy. So this test also fails when an argument
has the wrong type.

## Play the client

`Recorder::new(results=...)` gives the answers of a client to `invoke`. Here the person says no:

```moonbit notest
async test "a client that does not confirm stays in the room" {
  let recorder = @hubs.Recorder::new(results=[Result(Bool(false))])
  let context = recorder.context(@signalr.ConnectionId::parse("ana-1"))

  let error = try {
    room_hub().invoke(context, call("leaveRoom", [String("lobby")])) |> ignore
    "no error"
  } catch {
    @signalr.HubError(text) => text
    error => raise error
  }

  assert_eq(error, "you stayed")
  assert_eq(recorder.group_changes(), [])
}
```

## More things to give the recorder

| To test | Write |
| --- | --- |
| A signed-in user | `recorder.context(id, identity=@signalr.Identity::user(user))` |
| A role | `Identity::user(user, claims=[("role", "admin")])` |
| An upload stream | `Recorder::new(uploads=[(stream_id, [Int(1L), Int(2L)])])`, with that ID in `stream_ids` of the call |
| A stream to the client | `hub.stream(context, call, item => items.push(item))` with `kind: Stream` |

## Who is in a room?

`Membership` is the same value that the real hub uses to find the connections of a target. It has
no I/O, so a normal test can use it:

```moonbit notest
test "a group target leaves out the caller" {
  let ana = @signalr.ConnectionId::parse("ana-1")
  let bob = @signalr.ConnectionId::parse("bob-1")
  let lobby = @signalr.GroupName::parse("lobby")
  let members = @hubs.Membership::empty()
    .connect(ana, None)
    .connect(bob, None)
    .join(ana, lobby)
    .join(bob, lobby)

  assert_eq(members.resolve(OthersInGroup(lobby, ana)), [bob])
}
```

## Run them

```shell
moon test --target native
```

Keep one test with a real client for the parts that the recorder does not have: the address, the token
in the request and the proxy. Start the server and call it with the client that your users have.
