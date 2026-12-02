///|
/// A service with methods that fail, wait or never end, and a record of the
/// disconnect causes.
fn behavior_service(
  causes : Array[@signalr.DisconnectCause],
  started? : @async.Queue[Unit],
) -> @server.HubService raise {
  let names = ["fail", "hub", "slow", "forever"]
  let mut contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
  for name in names {
    contract = contract.server(
      @signalr.HubMethod::call(
        @signalr.MethodName::parse(name),
        @signalr.args0(),
        @signalr.unit(),
      ),
    )
  }
  @server.HubService::new(
    contract,
    invoke=(_, call) => {
      if started is Some(started) {
        started.put(())
      }
      match call.target.to_string() {
        "fail" => fail("secret detail")
        "hub" => raise @signalr.HubError("visible text")
        "slow" => {
          @async.sleep(100)
          None
        }
        _ => {
          @async.sleep(10000)
          None
        }
      }
    },
    disconnected=(_, cause) => causes.push(cause),
  )
}

///|
/// Connect to the hub `/test` with no negotiate and complete the handshake.
async fn connect_test(address : String) -> @websocket.Conn {
  let ws = @websocket.Conn::connect("ws://\{address}/test")
  ws.send_text(@signalr.HandshakeRequest::json().to_frame())
  assert_eq(next_text(ws), "{}\u{1E}")
  ws
}

///|
fn invocation(id : String, target : String) -> String {
  "{\"type\":1,\"invocationId\":\"\{id}\",\"target\":\"\{target}\",\"arguments\":[]}\u{1E}"
}

///|
async test "an idle connection gets one Ping, and a silent client is closed" {
  let causes = []
  let time = ManualClock::new()
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/test"),
    clock=time.clock(),
  )
  with_server(options~, service=behavior_service(causes), (address, _) => {
    let ws = connect_test(address)
    let start = time.time
    assert_eq(time.advance_until(() => next_text(ws)), "{\"type\":6}\u{1E}")
    assert_true(time.time - start >= 15000L)
    let close = time.advance_until(() => next_text(ws))
    assert_true(time.time - start >= 30000L)
    assert_true(close.contains("Client timeout elapsed"), msg=close)
    ws.close()
    while causes.is_empty() {
      @async.sleep(1)
    }
    assert_eq(causes, [TimedOut])
  })
}

///|
async test "no handshake in 15 seconds ends the WebSocket" {
  let causes = []
  let time = ManualClock::new()
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/test"),
    clock=time.clock(),
  )
  with_server(options~, service=behavior_service(causes), (address, _) => {
    let ws = @websocket.Conn::connect("ws://\{address}/test")
    let start = time.time
    let ended = time.advance_until(() => {
      try {
        ignore(ws.recv().read_all())
        false
      } catch {
        _ => true
      }
    })
    assert_true(ended)
    assert_true(time.time - start >= 15000L)
    // The hub never had the connection.
    assert_eq(causes, [])
    ws.close()
  })
}

///|
async test "a TCP connection with no request ends" {
  let time = ManualClock::new()
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/test"),
    max_connections=@signalr.CountLimit::of(1),
    clock=time.clock(),
  )
  with_server(options~, service=behavior_service([]), (address, _) => {
    let idle = @socket.Tcp::connect(@socket.Addr::parse(address))
    let start = time.time
    // The server accepts the idle connection first, so the only place is taken until
    // that connection ends.
    let code = time.advance_until(() => {
      let (response, _) = @http.request_text(
        Post,
        "http://\{address}/test/negotiate",
        "",
      )
      response.code
    })
    assert_eq(code, 200)
    assert_true(time.time - start >= 15000L)
    idle.close()
  })
}

///|
async test "unexpected errors are generic unless detailed errors are on" {
  for detailed in [false, true] {
    let options = @server.ServerOptions::new(
      @signalr.EndpointPath::parse("/test"),
      detailed_errors=detailed,
    )
    with_server(options~, service=behavior_service([]), (address, _) => {
      let ws = connect_test(address)
      ws.send_text(invocation("1", "fail"))
      let text = next_text(ws)
      assert_true(
        text.contains(
          "An unexpected error occurred invoking 'fail' on the server.",
        ),
      )
      assert_eq(text.contains("secret detail"), detailed)
      ws.send_text(invocation("2", "hub"))
      assert_eq(
        next_text(ws),
        "{\"type\":3,\"invocationId\":\"2\",\"error\":\"visible text\"}\u{1E}",
      )
      ws.close()
    })
  }
}

///|
async test "a stop waits for an open invocation and then sends Close" {
  let causes = []
  let started : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    behavior_service(causes, started~),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let ws = connect_test(server.address())
    ws.send_text(invocation("1", "slow"))
    started.get()
    let report = server.stop(drain_limit=@signalr.TimeLimit::seconds(2))
    assert_eq(report, { connections: 1, cancelled: 0, })
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"1\"}\u{1E}")
    assert_eq(next_text(ws), "{\"type\":7,\"allowReconnect\":true}\u{1E}")
    assert_true(causes.contains(ServerStopped))
    ws.close()
    group.return_immediately()
  })
}

///|
async test "the drain time limit cancels an invocation and reports it" {
  let started : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    behavior_service([], started~),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let ws = connect_test(server.address())
    ws.send_text(invocation("1", "forever"))
    started.get()
    let report = server.stop(drain_limit=@signalr.TimeLimit::milliseconds(150L))
    assert_eq(report, { connections: 1, cancelled: 1, })
    assert_eq(next_text(ws), "{\"type\":7,\"allowReconnect\":true}\u{1E}")
    ws.close()
    group.return_immediately()
  })
}
