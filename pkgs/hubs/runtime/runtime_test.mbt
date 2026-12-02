///|
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => panic()
  }
}

///|
fn group(text : String) -> @signalr.GroupName {
  @signalr.GroupName::parse(text) catch {
    _ => panic()
  }
}

///|
let text_method : (String) -> @signalr.HubMethod[(String, String), Unit] = text => {
  @signalr.HubMethod::call(
    name(text),
    @signalr.args2(@signalr.string(), @signalr.string()),
    @signalr.unit(),
  )
}

///|
let note : @signalr.ClientMethod[String] = @signalr.ClientMethod::new(
  name("note"),
  @signalr.args1(@signalr.string()),
)

///|
let confirm : @signalr.ClientCall[Unit, Bool] = @signalr.ClientCall::new(
  name("confirm"),
  @signalr.args0(),
  @signalr.bool(),
)

///|
/// A hub with the methods `send(to, text)`, `group(change, name)` and
/// `misc(what, value)`. `log` gets the life of each connection.
fn test_hub(log : Array[String]) -> @hubs.Hub raise {
  let send = text_method("send")
  let change = text_method("group")
  let misc = text_method("misc")
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
    .server(send)
    .server(change)
    .server(misc)
    .client(note)
    .client_call(confirm)
  @hubs.bind(contract)
  .on(send, (context, arguments) => {
    let (to, text) = arguments
    let clients = context.clients()
    match to.split(":").map(part => part.to_owned()).collect() {
      ["all"] => clients.all().send(note, text)
      ["others"] => clients.others().send(note, text)
      ["caller"] => clients.caller().send(note, text)
      ["group", room] => clients.group(group(room)).send(note, text)
      ["room", room] => clients.others_in_group(group(room)).send(note, text)
      ["user", user] =>
        clients.user(@signalr.UserId::parse(user)).send(note, text)
      _ => fail("unknown target")
    }
  })
  .on(change, (context, arguments) => {
    let (change, room) = arguments
    match change {
      "add" => context.groups().add(context.connection_id(), group(room))
      _ => context.groups().remove(context.connection_id(), group(room))
    }
  })
  .on(misc, (context, arguments) => {
    match arguments.0 {
      "refuse" => raise @signalr.HubError("room is full")
      "fail" => fail("secret detail")
      "confirm" => {
        let result = "\{context.clients().caller().invoke(confirm, ())}" catch {
            @hubs.ClientCallError::Disconnected(_) => "disconnected"
            @hubs.ClientCallError::ClientFailed(text) => "failed \{text}"
            error => raise error
          }
        log.push("confirm \{result}")
      }
      _ => log.push(arguments.1)
    }
  })
  .on_connected(context => {
    log.push(
      "connected \{context.user_id().map(id => id.to_string()).unwrap_or("-")}",
    )
    if context.user_id() is Some(user) && user.to_string() == "eve" {
      raise @signalr.HubError("not you")
    }
  })
  .on_disconnected((_, cause) => {
    log.push(
      match cause {
        ClientClosed(_) => "client closed"
        ProtocolViolation(_) => "protocol error"
        SlowClient => "slow client"
        TimedOut => "timeout"
        TransportError(_) => "transport"
        ServerStopped => "server stopped"
        _ => "other"
      },
    )
  })
  .build()
}

///|
async fn with_hub(
  log : Array[String],
  body : async (String, @hub_runtime.HubRuntime, @server.Server) -> Unit,
) -> Unit {
  @actors.scope(scope => {
    let running = @hub_runtime.HubRuntime::start(scope, test_hub(log))
    let options = @server.ServerOptions::new(
      @signalr.EndpointPath::parse("/test"),
      authenticate=credentials => {
        match credentials.token {
          Some(token) =>
            @signalr.Identity::user(@signalr.UserId::parse(token.expose()))
          None => @signalr.Identity::anonymous()
        }
      },
    )
    let server = @server.Server::bind(
      @server.BindAddress::parse("127.0.0.1:0"),
      options,
      running.service(),
    )
    @async.with_task_group(tasks => {
      tasks.spawn_bg(no_wait=true, () => server.run())
      body(server.address(), running, server)
      tasks.return_immediately()
    })
  })
}

///|
async fn next_text(ws : @websocket.Conn) -> String {
  @utf8.decode(ws.recv().read_all()).trim_end(chars="\u{1E}").to_owned()
}

///|
/// Open a connection of `user`, and wait until its connect handler ran.
async fn open(address : String, user : String) -> @websocket.Conn {
  let query = if user.is_empty() { "" } else { "?access_token=\{user}" }
  let ws = @websocket.Conn::connect("ws://\{address}/test\{query}")
  ws.send_text(@signalr.HandshakeRequest::json().to_frame())
  assert_eq(next_text(ws), "{}")
  invoke(ws, "misc", "log", "ready")
  ws
}

///|
/// Invoke a method of the test hub and wait for its Completion with no error.
async fn invoke(
  ws : @websocket.Conn,
  target : String,
  first : String,
  second : String,
) -> Unit {
  assert_eq(
    invoke_text(ws, target, first, second),
    "{\"type\":3,\"invocationId\":\"i\"}",
  )
}

///|
async fn invoke_text(
  ws : @websocket.Conn,
  target : String,
  first : String,
  second : String,
) -> String {
  ws.send_text(
    "{\"type\":1,\"invocationId\":\"i\",\"target\":\"\{target}\",\"arguments\":[\"\{first}\",\"\{second}\"]}\u{1E}",
  )
  next_text(ws)
}

///|
/// Send a message with no reply from `ws`.
async fn post(ws : @websocket.Conn, to : String, text : String) -> Unit {
  ws.send_text(
    "{\"type\":1,\"target\":\"send\",\"arguments\":[\"\{to}\",\"\{text}\"]}\u{1E}",
  )
}

///|
/// The notes that `ws` gets before the note `end`.
async fn notes(ws : @websocket.Conn) -> Array[String] {
  let found = []
  for ;; {
    let text = next_text(ws)
    let prefix = "{\"type\":1,\"target\":\"note\",\"arguments\":[\""
    assert_true(text.has_prefix(prefix), msg=text)
    let body = text[prefix.length():text.length() - 3].to_owned()
    if body == "end" {
      return found
    }
    found.push(body)
  }
}

///|
async test "sends reach all, the others, the caller, a group and a user" {
  with_hub([], (address, running, _) => {
    let a = open(address, "ana")
    let b = open(address, "bob")
    let c = open(address, "ana")
    assert_eq(running.connection_count(), 3)
    invoke(a, "group", "add", "room1")
    invoke(b, "group", "add", "room1")
    post(a, "others", "to others")
    post(a, "caller", "to caller")
    post(a, "room:room1", "to the others in room1")
    post(a, "group:room1", "to room1")
    post(a, "user:ana", "to ana")
    post(a, "user:nobody", "to nobody")
    post(a, "all", "end")
    assert_eq(notes(a), ["to caller", "to room1", "to ana"])
    assert_eq(notes(b), ["to others", "to the others in room1", "to room1"])
    assert_eq(notes(c), ["to others", "to ana"])
    for ws in [a, b, c] {
      ws.close()
    }
  })
}

///|
async test "a connection leaves its groups on a request and when it ends" {
  let log = []
  with_hub(log, (address, running, _) => {
    let a = open(address, "")
    let b = open(address, "")
    let c = open(address, "")
    for ws in [a, b, c] {
      invoke(ws, "group", "add", "room1")
    }
    invoke(b, "group", "remove", "room1")
    invoke(b, "group", "remove", "room2")
    c.close()
    while running.connection_count() > 2 {
      @async.sleep(5)
    }
    post(a, "group:room1", "to room1")
    post(a, "all", "end")
    assert_eq(notes(a), ["to room1"])
    assert_eq(notes(b), [])
    a.close()
    b.close()
  })
  assert_true(log.contains("transport"))
}

///|
async test "sends from outside a hub method, and 1000 sends to one client in order" {
  with_hub([], (address, running, _) => {
    let a = open(address, "")
    for n in 0..<1000 {
      running.clients().all().send(note, "\{n}")
      if n % 50 == 49 {
        // The client reads a part before the next sends.
        running.clients().all().send(note, "end")
        let first = n - 49
        assert_eq(notes(a), Array::makei(50, i => (first + i).to_string()))
      }
    }
    a.close()
  })
}

///|
async test "a client gives a typed result, an error, or leaves first" {
  let log = []
  with_hub(log, (address, _, _) => {
    let ws = open(address, "")
    for reply in ["\"result\":true", "\"error\":\"busy\""] {
      let call = invoke_text(ws, "misc", "confirm", "")
      assert_true(call.contains("\"target\":\"confirm\""))
      let start = call.find("\"invocationId\":\"").unwrap() + 16
      let rest = call[start:].to_owned()
      let id = rest[:rest.find("\"").unwrap()].to_owned()
      ws.send_text("{\"type\":3,\"invocationId\":\"\{id}\",\{reply}}\u{1E}")
      assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"i\"}")
    }
    ignore(invoke_text(ws, "misc", "confirm", ""))
    ws.close()
    while !log.contains("transport") {
      @async.sleep(5)
    }
  })
  assert_eq(log, [
    "connected -", "ready", "confirm true", "confirm failed busy", "confirm disconnected",
    "transport",
  ])
}

///|
async test "errors of handlers, and the connection stays open" {
  with_hub([], (address, _, _) => {
    let ws = open(address, "")
    assert_eq(
      invoke_text(ws, "misc", "refuse", ""),
      "{\"type\":3,\"invocationId\":\"i\",\"error\":\"room is full\"}",
    )
    let unexpected = invoke_text(ws, "misc", "fail", "")
    assert_true(unexpected.contains("invoking 'misc' on the server"))
    assert_false(unexpected.contains("secret"))
    assert_true(
      invoke_text(ws, "mics", "", "").contains("Unknown hub method 'mics'"),
    )
    invoke(ws, "misc", "log", "still open")
    ws.close()
  })
}

///|
async test "the life of a connection, and a connection that the hub refuses" {
  let log = []
  with_hub(log, (address, running, server) => {
    let ws = open(address, "ana")
    ws.send_text("{\"type\":7}\u{1E}")
    while !log.contains("client closed") {
      @async.sleep(5)
    }
    ws.close()
    assert_eq(log, ["connected ana", "ready", "client closed"])
    log.clear()
    let refused = @websocket.Conn::connect(
      "ws://\{address}/test?access_token=eve",
    )
    refused.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(refused), "{}")
    assert_eq(next_text(refused), "{\"type\":7,\"error\":\"not you\"}")
    refused.close()
    while running.connection_count() > 0 {
      @async.sleep(5)
    }
    assert_eq(log, ["connected eve"])
    log.clear()
    let last = open(address, "bob")
    ignore(server.stop())
    assert_eq(next_text(last), "{\"type\":7,\"allowReconnect\":true}")
    assert_eq(log, ["connected bob", "ready", "server stopped"])
    last.close()
  })
}

///|
async test "the hub gets the cause of a protocol error" {
  let log = []
  with_hub(log, (address, _, _) => {
    let ws = open(address, "")
    ws.send_text("{\"type\":9}\u{1E}")
    assert_true(next_text(ws).contains("not supported"))
    ws.close()
    while log.length() < 3 {
      @async.sleep(1)
    }
  })
  assert_eq(log, ["connected -", "ready", "protocol error"])
}

///|
async test "a send to all ends only the client that does not read" {
  let log = []
  with_hub(log, (address, running, _) => {
    let slow = open(address, "")
    let healthy = open(address, "")
    let text = "x".repeat(100000)
    let mut sent = 0
    while !log.contains("slow client") {
      assert_true(sent < 2000)
      for _ in 0..<10 {
        running.clients().all().send(note, text)
        sent += 1
      }
      running.clients().all().send(note, "end")
      assert_eq(notes(healthy).length(), 10)
    }
    while running.connection_count() > 1 {
      @async.sleep(1)
    }
    // The healthy client still works.
    invoke(healthy, "misc", "log", "still here")
    slow.close()
    healthy.close()
  })
  assert_true(log.contains("still here"))
}
