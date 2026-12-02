///|
fn add_method() -> @signalr.HubMethod[(Int32, Int32), Int32] raise {
  @signalr.HubMethod::call(
    @signalr.MethodName::parse("add"),
    @signalr.args2(@signalr.int(), @signalr.int()),
    @signalr.int(),
  )
}

///|
fn calc_service() -> @server.HubService raise {
  let add = add_method()
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("calc")).server(
    add,
  )
  @server.HubService::new(contract, invoke=(_, call) => {
    let (a, b) = add.arguments().decode(call.arguments)
    Some(add.result().encode(a + b))
  })
}

///|
/// Read the next text message of `ws`.
async fn next_text(ws : @websocket.Conn) -> String {
  @utf8.decode(ws.recv().read_all())
}

///|
async test "serve one handshake and one invocation" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
  )
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    options,
    calc_service(),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let base = "http://\{server.address()}/calc"
    let (response, body) = @http.request_text(
      Post,
      "\{base}/negotiate?negotiateVersion=1",
      "",
    )
    assert_eq(response.code, 200)
    guard @signalr.NegotiateResponse::parse(body.text())
      is Connection(connection) else {
      fail("expected a connection")
    }
    let ws = @websocket.Conn::connect(
      "ws://\{server.address()}/calc?id=\{connection.transport_id()}",
    )
    ws.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(ws), "{}\u{1E}")
    ws.send_text(
      "{\"type\":1,\"invocationId\":\"1\",\"target\":\"add\",\"arguments\":[2,3]}\u{1E}",
    )
    assert_eq(
      next_text(ws),
      "{\"type\":3,\"invocationId\":\"1\",\"result\":5}\u{1E}",
    )
    ws.close()
    let report = server.stop()
    assert_true(report.cancelled == 0)
    group.return_immediately()
  })
}

///|
/// Start a calc server on a free port with `entropy`, run `body` with its
/// address, and stop the server.
async fn with_server(
  body : async (String, @server.Server) -> Unit,
  entropy~ : @server.Entropy = @server.Entropy::platform(),
  options? : @server.ServerOptions,
  service? : @server.HubService,
) -> Unit {
  let options = match options {
    Some(value) => value
    None => @server.ServerOptions::new(@signalr.EndpointPath::parse("/calc"))
  }
  let service = match service {
    Some(value) => value
    None => calc_service()
  }
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    options,
    service,
    entropy~,
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    body(server.address(), server)
    group.return_immediately()
  })
}

///|
/// The status code of a refused WebSocket upgrade, or 101 when it succeeds.
async fn upgrade_status(url : String) -> Int32 {
  try {
    let ws = @websocket.Conn::connect(url)
    ws.close()
    101
  } catch {
    @websocket.WebSocketError::HandshakeRejected(_, response) => response.code
    _ => 0
  }
}

///|
async test "negotiate gives IDs from the entropy input" {
  let entropy = @server.Entropy::fixed([
    // The bind checks the source with the first value.
    b"################", b"0123456789abcdef", b"fedcba9876543210",
  ])
  with_server(entropy~, (address, _) => {
    let (_, body) = @http.request_text(
      Post,
      "http://\{address}/calc/negotiate?negotiateVersion=1",
      "",
    )
    guard @signalr.NegotiateResponse::parse(body.text())
      is Connection(connection) else {
      fail("expected a connection")
    }
    assert_eq(connection.connection_id.to_string(), "MDEyMzQ1Njc4OWFiY2RlZg")
    assert_eq(connection.transport_id(), "ZmVkY2JhOTg3NjU0MzIxMA")
    // The entropy has no more bytes, so the server gives no predictable ID.
    let (refused, _) = @http.request_text(
      Post,
      "http://\{address}/calc/negotiate?negotiateVersion=1",
      "",
    )
    assert_eq(refused.code, 500)
  })
}

///|
async test "negotiate version 0 and then the upgrade with the connection ID" {
  with_server((address, _) => {
    let (_, body) = @http.request_text(
      Post,
      "http://\{address}/calc/negotiate",
      "",
    )
    guard @signalr.NegotiateResponse::parse(body.text())
      is Connection(connection) else {
      fail("expected a connection")
    }
    assert_eq(connection.negotiate_version(), Version0)
    let ws = @websocket.Conn::connect(
      "ws://\{address}/calc?id=\{connection.connection_id}",
    )
    ws.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(ws), "{}\u{1E}")
    ws.close()
  })
}

///|
async test "unknown IDs, a second WebSocket and other paths" {
  with_server((address, _) => {
    assert_eq(upgrade_status("ws://\{address}/calc?id=nope"), 404)
    let (_, body) = @http.request_text(
      Post,
      "http://\{address}/calc/negotiate?negotiateVersion=1",
      "",
    )
    guard @signalr.NegotiateResponse::parse(body.text())
      is Connection(connection) else {
      fail("expected a connection")
    }
    // A version 1 connection does not accept its connection ID.
    assert_eq(
      upgrade_status("ws://\{address}/calc?id=\{connection.connection_id}"),
      404,
    )
    let url = "ws://\{address}/calc?id=\{connection.transport_id()}"
    let ws = @websocket.Conn::connect(url)
    assert_eq(upgrade_status(url), 409)
    ws.close()
    let (other, _) = @http.request_text(
      Post,
      "http://\{address}/news/negotiate",
      "",
    )
    assert_eq(other.code, 404)
    // A client that skips negotiation connects with no ID.
    let direct = @websocket.Conn::connect("ws://\{address}/calc")
    direct.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(direct), "{}\u{1E}")
    direct.close()
  })
}

///|
async test "a source with no random bytes fails the bind" {
  let failed = try {
    ignore(
      @server.Server::bind(
        @server.BindAddress::parse("127.0.0.1:0"),
        @server.ServerOptions::new(@signalr.EndpointPath::parse("/calc")),
        calc_service(),
        entropy=@server.Entropy::fixed([]),
      ),
    )
    false
  } catch {
    @server.ServerError::NoEntropy => true
    error => raise error
  }
  assert_true(failed)
}

///|
test "a bind address is an IP address and a port" {
  assert_eq(
    @server.BindAddress::parse("127.0.0.1:5000").to_string(),
    "127.0.0.1:5000",
  )
  for
    text in [
      "", "127.0.0.1", "localhost:5000", "127.0.0.1:70000", "300.0.0.1:1",
    ] {
    let error = try {
      ignore(@server.BindAddress::parse(text))
      None
    } catch {
      err => Some(err)
    }
    assert_true(
      error is Some(InvalidBindAddress(text=failed)) && failed == text,
    )
  }
}

///|
async test "stop ends run and frees the address" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
  )
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    options,
    calc_service(),
  )
  let address = server.address()
  @async.with_task_group(group => {
    let running = group.spawn(() => server.run())
    // The accept waits for a client after this reply.
    assert_eq(upgrade_status("ws://\{address}/calc"), 101)
    let first = group.spawn(() => server.stop())
    let second = group.spawn(() => server.stop())
    ignore(first.wait())
    ignore(second.wait())
    running.wait()
  })
  let again = @server.Server::bind(
    @server.BindAddress::parse(address),
    options,
    calc_service(),
  )
  // A stop with no run closes the socket too, and a later run ends at once.
  ignore(again.stop())
  again.run()
}
