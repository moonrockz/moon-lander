///|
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

///|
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

///|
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

///|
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
