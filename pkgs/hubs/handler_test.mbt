///|
/// A chat with one room rule: a room name is not empty.
#derive(Eq, Debug)
struct RoomName {
  text : String
}

///|
suberror RoomError {
  EmptyRoom
}

///|
fn RoomName::parse(text : String) -> RoomName raise RoomError {
  guard !text.is_empty() else { raise EmptyRoom }
  { text, }
}

///|
fn method_name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => panic()
  }
}

///|
let room_name : @signalr.Codec[RoomName] = @signalr.string().parse(
  RoomName::parse,
  room => room.text,
)

///|
let send_message : @signalr.HubMethod[(RoomName, String, String), Unit] = @signalr.HubMethod::call(
  method_name("sendMessage"),
  @signalr.args3(room_name, @signalr.string(), @signalr.string()),
  @signalr.unit(),
)

///|
let join_room : @signalr.HubMethod[RoomName, Unit] = @signalr.HubMethod::call(
  method_name("joinRoom"),
  @signalr.args1(room_name),
  @signalr.unit(),
)

///|
let history : @signalr.HubMethod[Int32, String] = @signalr.HubMethod::stream(
  method_name("history"),
  @signalr.args1(@signalr.int()),
  @signalr.string(),
)

///|
let receive_message : @signalr.ClientMethod[(String, String)] = @signalr.ClientMethod::new(
  method_name("receiveMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
)

///|
let confirm : @signalr.ClientCall[String, Bool] = @signalr.ClientCall::new(
  method_name("confirm"),
  @signalr.args1(@signalr.string()),
  @signalr.bool(),
)

///|
fn chat() -> @signalr.HubContract raise {
  @signalr.HubContract::new(@signalr.HubName::parse("chat"))
  .server(send_message)
  .server(join_room)
  .server(history)
  .client(receive_message)
  .client_call(confirm)
}

///|
fn chat_hub() -> @hubs.Hub raise {
  @hubs.bind(chat())
  .on(send_message, (context, arguments) => {
    let (room, name, text) = arguments
    context
    .clients()
    .others_in_group(@signalr.GroupName::parse(room.text))
    .send(receive_message, (name, text))
  })
  .on(
    join_room,
    (context, room) => {
      guard context.clients().caller().invoke(confirm, "join \{room.text}?") else {
        raise @signalr.HubError("you did not confirm")
      }
      context
      .groups()
      .add(context.connection_id(), @signalr.GroupName::parse(room.text))
    },
    policy=identity => identity.user_id() is Some(_),
  )
  .on_stream(history, (_, count, emit) => {
    for n in 1..<=count {
      emit("message \{n}")
    }
  })
  .build()
}

///|
fn call(
  target : String,
  arguments : Array[@signalr.HubValue],
  kind~ : @signalr.CallKind = Single,
) -> @signalr.Call raise {
  {
    invocation_id: Some(@signalr.InvocationId::parse("1")),
    kind,
    target: @signalr.MethodName::parse(target),
    arguments: ReadOnlyArray::from_array(arguments),
    stream_ids: ReadOnlyArray::from_array([]),
    headers: @signalr.Headers::empty(),
  }
}

///|
/// The text of the `HubError` that `run` raises, or an empty text.
async fn hub_error(run : async () -> Unit) -> String {
  try {
    run()
    ""
  } catch {
    @signalr.HubError(text) => text
    error => raise error
  }
}

///|
test "a hub needs one handler for each hub method" {
  let error = try {
    ignore(
      @hubs.bind(chat())
      .on(send_message, (_, _) => ())
      .on_stream(history, (_, _, _) => ())
      .build(),
    )
    None
  } catch {
    err => Some(err)
  }
  guard error is Some(@hubs.BindError::MissingHandlers(names) as err) else {
    fail("expected missing handlers")
  }
  assert_eq(names, [join_room.name()])
  assert_true(err.message().contains("joinRoom"))
}

///|
test "a handler binds one time, to a method of the contract and of its kind" {
  let duplicate = try {
    ignore(
      @hubs.bind(chat())
      .on(send_message, (_, _) => ())
      .on(send_message, (_, _) => ()),
    )
    false
  } catch {
    @hubs.BindError::DuplicateHandler(name) => name == send_message.name()
    _ => false
  }
  assert_true(duplicate)
  let other : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
    method_name("other"),
    @signalr.args0(),
    @signalr.unit(),
  )
  let unknown = try {
    ignore(@hubs.bind(chat()).on(other, (_, _) => ()))
    false
  } catch {
    @hubs.BindError::NotInContract(name) => name == other.name()
    _ => false
  }
  assert_true(unknown)
  let wrong_kind = try {
    ignore(@hubs.bind(chat()).on(history, (_, _) => "x"))
    false
  } catch {
    @hubs.BindError::NotInContract(_) => true
    _ => false
  }
  assert_true(wrong_kind)
}

///|
async test "a handler gets typed arguments, and a test reads its target" {
  let recorder = @hubs.Recorder::new()
  let context = recorder.context(connection("A"))
  let result = chat_hub().invoke(
    context,
    call("sendMessage", [String("room1"), String("ana"), String("hi")]),
  )
  assert_eq(result, None)
  assert_eq(recorder.sent(), [
    {
      target: OthersInGroup(group("room1"), connection("A")),
      method_: receive_message.name(),
      arguments: [String("ana"), String("hi")],
    },
  ])
}

///|
async test "a wrong argument names the method and the argument" {
  let recorder = @hubs.Recorder::new()
  let context = recorder.context(connection("A"))
  let hub = chat_hub()
  assert_eq(
    hub_error(() => {
      ignore(
        hub.invoke(
          context,
          call("sendMessage", [Int(1L), String("ana"), String("hi")]),
        ),
      )
    }),
    "Failed to invoke 'sendMessage': arguments[0]: expected a string, found an integer",
  )
  // The error of a domain type stays in the program.
  assert_eq(
    hub_error(() => {
      ignore(
        hub.invoke(
          context,
          call("sendMessage", [String(""), String("ana"), String("hi")]),
        ),
      )
    }),
    "Failed to invoke 'sendMessage': arguments[0]: the value is not valid",
  )
  assert_eq(
    hub_error(() => {
      ignore(hub.invoke(context, call("sendMessage", [String("room1")])))
    }),
    "Failed to invoke 'sendMessage': arguments: expected 3 items, found 1",
  )
  assert_eq(
    hub_error(() => ignore(hub.invoke(context, call("sendMesage", [])))),
    "Unknown hub method 'sendMesage'",
  )
  assert_eq(recorder.sent(), [])
}

///|
async test "a policy refuses a caller before the handler runs" {
  let recorder = @hubs.Recorder::new(results=[Result(Bool(true))])
  let hub = chat_hub()
  let join = call("joinRoom", [String("room1")])
  let text = hub_error(() => {
    ignore(hub.invoke(recorder.context(connection("A")), join))
  })
  assert_true(text.contains("not authorized"))
  assert_eq(recorder.sent(), [])
  let identity = @signalr.Identity::user(user("ana"))
  ignore(hub.invoke(recorder.context(connection("A"), identity~), join))
  assert_eq(recorder.group_changes(), [Added(connection("A"), group("room1"))])
}

///|
async test "a handler asks one client for a typed result" {
  let hub = chat_hub()
  let identity = @signalr.Identity::user(user("ana"))
  let join = call("joinRoom", [String("room1")])
  let refused = @hubs.Recorder::new(results=[Result(Bool(false))])
  assert_eq(
    hub_error(() => {
      ignore(hub.invoke(refused.context(connection("A"), identity~), join))
    }),
    "you did not confirm",
  )
  assert_eq(refused.sent()[0].arguments, [String("join room1?")])
  let replies : Array[(Array[@signalr.Outcome], @hubs.ClientCallError)] = [
    ([Error("busy")], ClientFailed("busy")),
    ([], Disconnected(connection("A"))),
  ]
  for reply in replies {
    let recorder = @hubs.Recorder::new(results=reply.0)
    let context = recorder.context(connection("A"), identity~)
    let error = try {
      ignore(hub.invoke(context, join))
      None
    } catch {
      @hubs.ClientCallError::Disconnected(id) =>
        Some(@hubs.ClientCallError::Disconnected(id))
      @hubs.ClientCallError::ClientFailed(text) => Some(ClientFailed(text))
      error => raise error
    }
    assert_eq(error, Some(reply.1))
  }
}

///|
async test "a stream handler sends typed items" {
  let items = []
  chat_hub().stream(
    @hubs.Recorder::new().context(connection("A")),
    call("history", [Int(2L)], kind=Stream),
    item => items.push(item),
  )
  assert_eq(items, [String("message 1"), String("message 2")])
}

///|
async test "a handler reads the upload streams of its call" {
  let stream = @signalr.StreamId::parse("u1")
  let recorder = @hubs.Recorder::new(uploads=[(stream, [Int(1L), Int(2L)])])
  let context = recorder.context(connection("A"))
  let mut sum = 0
  for id in context.uploads() {
    while context.read_upload(id, @signalr.int()) is Some(n) {
      sum += n
    }
  }
  assert_eq(sum, 3)
}

///|
test "each client method gives its target" {
  let context = @hubs.Recorder::new().context(connection("A"))
  let clients = context.clients()
  let ids = ReadOnlyArray::from_array([connection("B")])
  let room = group("room1")
  let cases : Array[(@hubs.Target, @hubs.Target)] = [
    (clients.all().target(), All),
    (clients.caller().target(), Caller(connection("A"))),
    (clients.others().target(), Others(connection("A"))),
    (clients.client(connection("B")).target(), Connections(ids)),
    (clients.any().clients([connection("B")]).target(), Connections(ids)),
    (clients.any().all_except([connection("B")]).target(), AllExcept(ids)),
    (clients.group(room).target(), Groups(ReadOnlyArray::from_array([room]))),
    (
      clients.any().group_except(room, [connection("B")]).target(),
      GroupExcept(room, ids),
    ),
    (
      clients.others_in_group(room).target(),
      OthersInGroup(room, connection("A")),
    ),
    (
      clients.user(user("ana")).target(),
      Users(ReadOnlyArray::from_array([user("ana")])),
    ),
  ]
  for case in cases {
    assert_eq(case.0, case.1)
  }
}
