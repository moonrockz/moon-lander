///|
fn name_of(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => panic()
  }
}

///|
let add : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
  name_of("add"),
  @signalr.args2(@signalr.int(), @signalr.int()),
  @signalr.int(),
)

///|
let counter : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
  name_of("counter"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
let notify : @signalr.ClientMethod[String] = @signalr.ClientMethod::new(
  name_of("notify"),
  @signalr.args1(@signalr.string()),
)

///|
fn contract() -> @signalr.HubContract raise {
  @signalr.HubContract::new(@signalr.HubName::parse("calc"))
  .server(add)
  .server(counter)
  .client(notify)
}

///|
/// The events of one side.
fn of_side(
  events : Array[@signalr.Event],
  role : @signalr.Role,
) -> Array[@signalr.Output] {
  events.filter_map(event => {
    if event.role == role {
      Some(event.output)
    } else {
      None
    }
  })
}

///|
test "a duplicate hub method raises an error that names it" {
  let chat = @signalr.HubContract::new(@signalr.HubName::parse("chat"))
  let error = try {
    ignore(
      chat
      .server(add)
      .server(
        @signalr.HubMethod::call(
          name_of("add"),
          @signalr.args0(),
          @signalr.unit(),
        ),
      ),
    )
    None
  } catch {
    err => Some(err)
  }
  guard error is Some(DuplicateHubMethod(name) as err) else {
    fail("expected a duplicate")
  }
  assert_eq(name, name_of("add"))
  assert_true(err.message().contains("'add'"))
  let client_error = try {
    ignore(chat.client(notify).client(notify))
    None
  } catch {
    err => Some(err)
  }
  assert_true(client_error is Some(DuplicateClientMethod(_)))
}

///|
test "names that differ only in case are different methods" {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("chat"))
    .server(
      @signalr.HubMethod::call(
        name_of("send"),
        @signalr.args0(),
        @signalr.unit(),
      ),
    )
    .server(
      @signalr.HubMethod::call(
        name_of("Send"),
        @signalr.args0(),
        @signalr.unit(),
      ),
    )
  assert_eq(contract.hub_methods().length(), 2)
  // A hub method and a client method can have the same name.
  let both = contract.client(
    @signalr.ClientMethod::new(name_of("send"), @signalr.args0()),
  )
  assert_eq(both.client_methods().length(), 1)
}

///|
test "arguments check the number of parameters" {
  let error = try {
    ignore(add.arguments().decode(ReadOnlyArray::from_array([Int(1L)])))
    None
  } catch {
    err => Some(err)
  }
  guard error is Some(LengthMismatch(path~, expected~, found~)) else {
    fail("expected LengthMismatch")
  }
  assert_eq((path.to_string(), expected, found), ("arguments", 2, 1))
  assert_eq(add.arguments().encode((1, 2)), [Int(1L), Int(2L)])
  assert_eq(counter.arguments().decode(ReadOnlyArray::from_array([Int(3L)])), 3)
  assert_eq(@signalr.args0().decode(ReadOnlyArray::from_array([])), ())
}

///|
test "a full invoke between a client and a server state machine" {
  let contract = contract()
  let (pair, events) = @signalr.MemoryPair::connect()
  assert_eq(of_side(events, Server), [HandshakeCompleted])
  assert_eq(of_side(events, Client), [HandshakeCompleted])
  let (pair, invoked, events) = pair.client_call(
    Blocking,
    add.name(),
    add.arguments().encode((2, 3)),
  )
  guard of_side(events, Server) is [Dispatch(call)] else {
    fail("expected a dispatch")
  }
  guard contract.check_call(call) is Ok(info) else {
    fail("expected a known method")
  }
  assert_eq(info.name, add.name())
  let (a, b) = add.arguments().decode(call.arguments)
  guard call.invocation_id is Some(id) else { fail("expected an ID") }
  let (_, events) = pair.on_server(state => {
    state.complete(id, Result(add.result().encode(a + b)))
  })
  guard of_side(events, Client) is [Completed(done, Result(value))] else {
    fail("expected a completion")
  }
  assert_eq(Some(done), invoked.invocation_id)
  assert_eq(add.result().decode(value), 5)
}

///|
test "a full stream between a client and a server state machine" {
  let (pair, _) = @signalr.MemoryPair::connect()
  let (pair, invoked, events) = pair.client_call(
    Streaming,
    counter.name(),
    counter.arguments().encode(3),
  )
  guard of_side(events, Server)
    is [Dispatch({ invocation_id: Some(id), kind: Stream, arguments, .. })] else {
    fail("expected a stream dispatch")
  }
  let mut pair = pair
  let items = []
  for n in 1..<=counter.arguments().decode(arguments) {
    let (next, events) = pair.on_server(state => {
      state.send_item(id, counter.result().encode(n))
    })
    pair = next
    for output in of_side(events, Client) {
      if output is ItemReceived(_, value) {
        items.push(counter.result().decode(value))
      }
    }
  }
  let (_, events) = pair.on_server(state => state.complete(id, NoResult))
  assert_eq(items, [1, 2, 3])
  guard invoked.invocation_id is Some(stream) else { fail("expected an ID") }
  assert_eq(of_side(events, Client), [Completed(stream, NoResult)])
}

///|
test "a cancel between a client and a server state machine" {
  let (pair, _) = @signalr.MemoryPair::connect()
  let (pair, invoked, events) = pair.client_call(
    Streaming,
    counter.name(),
    counter.arguments().encode(100),
  )
  guard of_side(events, Server) is [Dispatch({ invocation_id: Some(id), .. })] else {
    fail("expected a dispatch")
  }
  let (pair, events) = pair.on_server(state => state.send_item(id, Int(1L)))
  assert_eq(of_side(events, Client), [ItemReceived(id, Int(1L))])
  guard invoked.invocation_id is Some(stream) else { fail("expected an ID") }
  let (pair, events) = pair.on_client(state => state.cancel(stream))
  assert_eq(of_side(events, Server), [CancelRequested(id)])
  // The server sends no more items, and still sends the Completion.
  let (pair, events) = pair.on_server(state => state.send_item(id, Int(2L)))
  assert_eq(events, [])
  let (pair, events) = pair.on_server(state => state.complete(id, NoResult))
  assert_eq(of_side(events, Client), [Completed(stream, NoResult)])
  assert_eq(pair.client_state().pending_calls(), 0)
  assert_eq(pair.server_state().open_calls(), 0)
}

///|
test "a call of the wrong kind completes with an error and no stream item" {
  let contract = contract()
  let (pair, _) = @signalr.MemoryPair::connect()
  let (pair, _, events) = pair.client_call(Blocking, counter.name(), [Int(3L)])
  guard of_side(events, Server) is [Dispatch(call)] else {
    fail("expected a dispatch")
  }
  guard contract.check_call(call) is Err(text) else {
    fail("expected a rejection")
  }
  assert_eq(
    text, "The client attempted to invoke the streaming 'counter' method with a non-streaming invocation.",
  )
  guard call.invocation_id is Some(id) else { fail("expected an ID") }
  let (_, events) = pair.on_server(state => state.complete(id, Error(text)))
  assert_eq(of_side(events, Client), [Completed(id, Error(text))])
  // A stream call of a single-result method, and an unknown method.
  let (pair, _) = @signalr.MemoryPair::connect()
  let (_, _, events) = pair.client_call(Streaming, add.name(), [
    Int(1L),
    Int(2L),
  ])
  guard of_side(events, Server) is [Dispatch(stream_call)] else {
    fail("expected a dispatch")
  }
  assert_true(
    contract.check_call(stream_call) is Err(text) &&
    text.contains("non-streaming 'add'"),
  )
  let (pair, _) = @signalr.MemoryPair::connect()
  let (_, _, events) = pair.client_call(Blocking, name_of("nope"), [])
  guard of_side(events, Server) is [Dispatch(unknown)] else {
    fail("expected a dispatch")
  }
  assert_eq(contract.check_call(unknown), Err("Unknown hub method 'nope'"))
}

///|
test "the server calls a client method" {
  let (pair, _) = @signalr.MemoryPair::connect()
  let (_, events) = pair.on_server(state => {
    let (next, _, outputs) = state.call(
      NonBlocking,
      notify.name(),
      notify.arguments().encode("hello"),
    )
    (next, outputs)
  })
  guard of_side(events, Client) is [Dispatch(call)] else {
    fail("expected a dispatch")
  }
  assert_eq(call.target, notify.name())
  assert_eq(notify.arguments().decode(call.arguments), "hello")
  assert_eq(call.invocation_id, None)
}
