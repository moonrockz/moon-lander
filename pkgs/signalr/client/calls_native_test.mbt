///|
let confirm : @signalr.ClientCall[String, Bool] = @signalr.ClientCall::new(
  name("confirm"),
  @signalr.args1(@signalr.string()),
  @signalr.bool(),
)

///|
let ask : @signalr.HubMethod[Unit, String] = @signalr.HubMethod::call(
  name("ask"),
  @signalr.args0(),
  @signalr.string(),
)

///|
/// Serve a hub whose method `ask` asks the caller to `confirm`, and gives the
/// outcome as text.
async fn with_asking_hub(body : async (@client.HubUrl) -> Unit) -> Unit {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
    .server(ask)
    .client_call(confirm)
  let service = @server.HubService::new(contract, invoke=(connection, _) => {
    let outcome = connection.invoke(
      confirm.name(),
      confirm.arguments().encode("sure?"),
    )
    Some(
      String(
        match outcome {
          Result(value) => "result \{confirm.result().decode(value)}"
          NoResult => "no result"
          Error(text) => "error \{text}"
        },
      ),
    )
  })
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    service,
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    body(@client.HubUrl::parse("http://\{server.address()}/test"))
    group.return_immediately()
  })
}

///|
async test "a client method with a result" {
  with_asking_hub(hub => {
    @client.connect(hub, connection => {
      connection.on_call(confirm, text => text == "sure?")
      assert_eq(connection.invoke(ask, ()), "result true")
    })
  })
}

///|
async test "a failed client handler sends only the text of a hub error" {
  let reported = []
  let options = @client.ClientOptions::new(on_handler_error=(method_, _) => {
    reported.push(method_.to_string())
  })
  with_asking_hub(hub => {
    @client.connect(hub, options~, connection => {
      connection.on_call(confirm, _ => raise @signalr.HubError("not now"))
      assert_eq(connection.invoke(ask, ()), "error not now")
      connection.on_call(confirm, _ => fail("secret detail"))
      assert_eq(
        connection.invoke(ask, ()),
        "error The client handler of 'confirm' failed.",
      )
    })
    // A client with no handler.
    @client.connect(hub, connection => {
      assert_eq(
        connection.invoke(ask, ()),
        "error Client didn't provide a result.",
      )
    })
  })
  assert_eq(reported, ["confirm", "confirm"])
}

///|
async test "no handshake response in the handshake timeout" {
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    @async.sleep(2000)
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(
      skip_negotiation=true,
      handshake_timeout=@signalr.TimeLimit::milliseconds(100L),
    )
    let failed = @client.connect(
      @client.HubUrl::parse("http://\{address}/chat"),
      options~,
      _ => false,
    ) catch {
      @client.ClientError::HandshakeFailed(text) => text.contains("in time")
      _ => false
    }
    assert_true(failed)
  })
}

///|
async test "a refused WebSocket gives its status and not the connection token" {
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    if request.path.contains("negotiate") {
      reply_json(
        conn, "{\"negotiateVersion\":1,\"connectionId\":\"c\",\"connectionToken\":\"secret-id\"}",
      )
    } else {
      conn.skip_request_body()
      conn.send_response(404, "Not Found")
      conn.end_response()
    }
  }
  with_raw(handler, address => {
    let text = @client.connect(
      @client.HubUrl::parse("http://\{address}/chat"),
      _ => "connected",
    ) catch {
      @client.ClientError::TransportFailed(_) as error => error.message()
      _ => "other error"
    }
    assert_true(text.contains("404"))
    assert_false(text.contains("secret-id"))
  })
}

///|
async test "an error of the body closes the connection and is raised" {
  let seen = new_seen()
  with_hub(seen, hub => {
    let closes = []
    let options = @client.ClientOptions::new(on_close=info => closes.push(info))
    let text = try {
      @client.connect(hub, options~, _ => raise @signalr.HubError("body"))
      "none"
    } catch {
      @signalr.HubError(text) => text
      _ => "other"
    }
    assert_eq(text, "body")
    assert_eq(closes, [{ error: None, allow_reconnect: false, }])
  })
}

///|
/// `sum` adds the items of an upload stream to its argument.
let sum : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::call(
  name("sum"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
async test "an upload stream of 500 items, and one that fails" {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test")).server(
    sum,
  )
  let service = @server.HubService::new(contract, invoke=(connection, call) => {
    let mut total = sum.arguments().decode(call.arguments)
    while connection.read_upload(call.stream_ids[0]) is Some(item) {
      total += @signalr.int().decode(item)
    }
    Some(sum.result().encode(total))
  })
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    service,
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    @client.connect(@client.HubUrl::parse("http://\{server.address()}/test"), connection => {
      let numbers = @client.Upload::new(@signalr.int(), emit => {
        for n in 1..<=500 {
          emit(n)
        }
      })
      assert_eq(connection.invoke(sum, 7, uploads=[numbers]), 125257)
      let broken = @client.Upload::new(@signalr.int(), emit => {
        emit(1)
        raise @signalr.HubError("no more numbers")
      })
      let text = connection.invoke(sum, 0, uploads=[broken]).to_string() catch {
          @signalr.HubError(text) => text
          error => raise error
        }
      assert_eq(text, "no more numbers")
    })
    group.return_immediately()
  })
}

///|
async test "send returns when the message is written, and fails on an ended connection" {
  let first : @async.Queue[String] = @async.Queue(kind=Unbounded)
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    first.put(@utf8.decode(ws.recv().read_all()))
    ws.send_text("{\"type\":7,\"error\":\"bye\"}\u{1E}")
    ignore(ws.recv().read_all())
  }
  with_raw(handler, address => {
    let ended : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
    let options = @client.ClientOptions::new(skip_negotiation=true, on_close=_ => {
      ignore(ended.try_put(()) catch { _ => false })
    })
    @client.connect(@client.HubUrl::parse("http://\{address}/chat"), options~, connection => {
      connection.send(log, "one")
      assert_eq(
        first.get(),
        "{\"type\":1,\"target\":\"log\",\"arguments\":[\"one\"]}\u{1E}",
      )
      ended.get()
      let error = try {
        connection.send(log, "two")
        None
      } catch {
        @client.ClientError::Disconnected(error~, ..) => error
        error => raise error
      }
      assert_eq(error, Some("bye"))
    })
  })
}

///|
async test "an access token with a line break fails before any request" {
  let options = @client.ClientOptions::new(access_token=() => {
    Some(@signalr.AccessToken::parse("SECRET\nTOKEN"))
  })
  let text = @client.connect(
    @client.HubUrl::parse("http://127.0.0.1:1/chat"),
    options~,
    _ => "connected",
  ) catch {
    @signalr.IdentifierError::InvalidIdentifier(_) as error => error.message()
    error => raise error
  }
  assert_true(text.contains("[REDACTED]"))
  assert_false(text.contains("SECRET"))
}
