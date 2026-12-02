///|
/// A service with methods that fail, wait or never end, and a record of the
/// disconnect causes.
fn behavior_service(
  causes : Array[@signalr.DisconnectCause],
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
async test "a silent client gets Pings and then a close with a timeout cause" {
  let causes = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/test"),
    keep_alive=@signalr.TimeLimit::milliseconds(100L),
    client_timeout=@signalr.TimeLimit::milliseconds(450L),
  )
  with_server(options~, service=behavior_service(causes), (address, _) => {
    let ws = connect_test(address)
    assert_eq(next_text(ws), "{\"type\":6}\u{1E}")
    let mut last = ""
    while !last.contains("\"type\":7") {
      last = next_text(ws)
    }
    assert_true(last.contains("timeout"))
    @async.sleep(50)
    assert_true(causes.contains(TimedOut))
    ws.close()
  })
}

///|
async test "no handshake in the handshake timeout ends the WebSocket" {
  let causes = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/test"),
    handshake_timeout=@signalr.TimeLimit::milliseconds(100L),
  )
  with_server(options~, service=behavior_service(causes), (address, _) => {
    let ws = @websocket.Conn::connect("ws://\{address}/test")
    let ended = try {
      ignore(ws.recv())
      false
    } catch {
      _ => true
    }
    assert_true(ended)
    // The hub never had the connection.
    assert_eq(causes, [])
    ws.close()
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
  let server = @server.Server::bind(
    "127.0.0.1:0",
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    behavior_service(causes),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let ws = connect_test(server.address())
    ws.send_text(invocation("1", "slow"))
    @async.sleep(20)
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
  let server = @server.Server::bind(
    "127.0.0.1:0",
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    behavior_service([]),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let ws = connect_test(server.address())
    ws.send_text(invocation("1", "forever"))
    @async.sleep(20)
    let report = server.stop(drain_limit=@signalr.TimeLimit::milliseconds(150L))
    assert_eq(report, { connections: 1, cancelled: 1, })
    assert_eq(next_text(ws), "{\"type\":7,\"allowReconnect\":true}\u{1E}")
    ws.close()
    group.return_immediately()
  })
}
