///|
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => panic()
  }
}

///|
let add_hub : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
  name("add"),
  @signalr.args2(@signalr.int(), @signalr.int()),
  @signalr.int(),
)

///|
let deny : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
  name("deny"),
  @signalr.args0(),
  @signalr.unit(),
)

///|
let log : @signalr.HubMethod[String, Unit] = @signalr.HubMethod::call(
  name("log"),
  @signalr.args1(@signalr.string()),
  @signalr.unit(),
)

///|
let slow : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
  name("slow"),
  @signalr.args0(),
  @signalr.unit(),
)

///|
let greet : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
  name("greet"),
  @signalr.args0(),
  @signalr.unit(),
)

///|
let restart : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
  name("restart"),
  @signalr.args0(),
  @signalr.unit(),
)

///|
let ticks : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
  name("ticks"),
  @signalr.args1(@signalr.int()),
  @signalr.int(),
)

///|
let receive_client : @signalr.ClientMethod[(String, String)] = @signalr.ClientMethod::new(
  name("receiveMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
)

///|
/// What the test hub saw.
struct Seen {
  logs : Array[String]
  slow_done : Ref[Bool]
  stream_cancelled : Ref[Bool]
}

///|
fn test_service(seen : Seen) -> @server.HubService raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
    .server(add_hub)
    .server(deny)
    .server(log)
    .server(slow)
    .server(greet)
    .server(restart)
    .server(ticks)
  @server.HubService::new(
    contract,
    invoke=(connection, call) => {
      match call.target.to_string() {
        "add" => {
          let (a, b) = add_hub.arguments().decode(call.arguments)
          Some(add_hub.result().encode(a + b))
        }
        "deny" => raise @signalr.HubError("denied")
        "log" => {
          seen.logs.push(log.arguments().decode(call.arguments))
          None
        }
        "slow" => {
          @async.sleep(200)
          seen.slow_done.val = true
          None
        }
        "greet" => {
          connection.send(name("receiveMessage"), [String("ana"), String("hi")])
          connection.send(name("unknownMethod"), [])
          None
        }
        _ => {
          connection.close(error="restart", allow_reconnect=true)
          @async.sleep(1000)
          None
        }
      }
    },
    stream=(_, call, emit) => {
      let count = ticks.arguments().decode(call.arguments)
      defer {
        seen.stream_cancelled.val = true
      }
      for n in 1..<=count {
        emit(Int(n.to_int64()))
        @async.sleep(20)
      }
      seen.stream_cancelled.val = false
    },
  )
}

///|
async fn with_hub(seen : Seen, body : async (String) -> Unit) -> Unit {
  let server = @server.Server::bind(
    "127.0.0.1:0",
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    test_service(seen),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    body("http://\{server.address()}/test")
    group.return_immediately()
  })
}

///|
fn new_seen() -> Seen {
  { logs: [], slow_done: Ref(false), stream_cancelled: Ref(false), }
}

///|
async test "start, invoke with a result and a hub error" {
  with_hub(new_seen(), hub => {
    @client.connect(hub, connection => {
      assert_true(connection.connection_id() is Some(_))
      assert_eq(connection.invoke(add_hub, (1, 2)), 3)
      let error = try {
        connection.invoke(deny, ())
        None
      } catch {
        @signalr.HubError(text) => Some(text)
        _ => None
      }
      assert_eq(error, Some("denied"))
    })
  })
}

///|
async test "send with no reply" {
  let seen = new_seen()
  with_hub(seen, hub => {
    @client.connect(hub, connection => {
      connection.send(log, "hello")
      // The next invocation runs after the log on the connection.
      assert_eq(connection.invoke(add_hub, (0, 0)), 0)
      @async.sleep(20)
    })
  })
  assert_eq(seen.logs, ["hello"])
}

///|
async test "client methods and a method with no handler" {
  let unknown = []
  let received = []
  with_hub(new_seen(), hub => {
    let options = @client.ClientOptions::new(on_unknown_method=method_ => {
      unknown.push(method_.to_string())
    })
    @client.connect(hub, options~, connection => {
      connection.on(receive_client, args => received.push(args))
      connection.invoke(greet, ())
      @async.sleep(50)
      // The connection stays open.
      assert_eq(connection.invoke(add_hub, (2, 2)), 4)
    })
  })
  assert_eq(received, [("ana", "hi")])
  assert_eq(unknown, ["unknownMethod"])
}

///|
async test "a stream and its cancellation" {
  let seen = new_seen()
  with_hub(seen, hub => {
    @client.connect(hub, connection => {
      let items = []
      connection.stream(ticks, 3, item => items.push(item))
      assert_eq(items, [1, 2, 3])
      let some = []
      @async.with_task_group(group => {
        let task = group.spawn(() => {
          connection.stream(ticks, 1000, item => some.push(item))
        })
        @async.sleep(70)
        task.cancel()
      })
      let count = some.length()
      @async.sleep(100)
      // Later items are ignored, and the server stopped the stream.
      assert_eq(some.length(), count)
      assert_true(count < 1000)
      assert_true(seen.stream_cancelled.val)
    })
  })
}

///|
async test "a .NET 10 server gets no CancelInvocation for an invocation" {
  let seen = new_seen()
  with_hub(seen, hub => {
    @client.connect(hub, connection => {
      @async.with_task_group(group => {
        let task = group.spawn(() => connection.invoke(slow, ()))
        @async.sleep(30)
        task.cancel()
      })
      // The server still runs the method to its end.
      @async.sleep(300)
      assert_true(seen.slow_done.val)
      assert_eq(connection.invoke(add_hub, (1, 1)), 2)
    })
  })
}

///|
async test "a Moon-Lander server gets a CancelInvocation for an invocation" {
  let seen = new_seen()
  with_hub(seen, hub => {
    let options = @client.ClientOptions::new(peer=MoonLander)
    @client.connect(hub, options~, connection => {
      @async.with_task_group(group => {
        let task = group.spawn(() => connection.invoke(slow, ()))
        @async.sleep(30)
        task.cancel()
      })
      @async.sleep(300)
      assert_false(seen.slow_done.val)
    })
  })
}

///|
async test "the server closes with an error and a reconnect hint" {
  let closes = []
  with_hub(new_seen(), hub => {
    let options = @client.ClientOptions::new(on_close=info => closes.push(info))
    @client.connect(hub, options~, connection => {
      let error = try {
        connection.invoke(restart, ())
        None
      } catch {
        @client.ClientError::Disconnected(error~, allow_reconnect~) =>
          Some((error, allow_reconnect))
        _ => None
      }
      assert_eq(error, Some((Some("restart"), true)))
    })
  })
  assert_eq(closes, [{ error: Some("restart"), allow_reconnect: true, }])
}

///|
/// Run a raw HTTP server on a free port with `handler` and give its address.
async fn with_raw(
  handler : async (@http.RequestHeader, @http.ServerConnection) -> Unit,
  body : async (String) -> Unit,
) -> Unit {
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"), reuse_addr=true)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      server.run_forever(allow_failure=true, handler)
    })
    body(server.local_addr().to_string())
    group.return_immediately()
  })
  server.close()
}

///|
async fn reply_json(conn : @http.ServerConnection, text : String) -> Unit {
  conn.skip_request_body()
  let bytes = @utf8.encode(text)
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  headers[@http.CaseInsensitiveString("Content-Length")] = bytes
    .length()
    .to_string()
  conn.send_response(200, "OK", extra_headers=headers)
  conn.write(bytes)
  conn.end_response()
}

///|
async test "a refused negotiate names the step" {
  with_raw((_, conn) => reply_json(conn, "{\"error\":\"not allowed\"}"), address => {
    let error = try {
      @client.connect("http://\{address}/chat", _ => ())
      None
    } catch {
      @client.ClientError::NegotiateFailed(text) => Some(text)
      _ => None
    }
    assert_eq(error, Some("not allowed"))
  })
}

///|
async test "a handshake error names the step" {
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{\"error\":\"no json\"}\u{1E}")
    @async.sleep(50)
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(skip_negotiation=true)
    let error = try {
      @client.connect("http://\{address}/chat", options~, _ => ())
      None
    } catch {
      @client.ClientError::HandshakeFailed(text) => Some(text)
      _ => None
    }
    assert_eq(error, Some("no json"))
  })
}

///|
async test "a negotiate redirect with an access token" {
  let bearers = []
  with_hub(new_seen(), hub => {
    let handler = async fn(
      request : @http.RequestHeader,
      conn : @http.ServerConnection,
    ) -> Unit {
      bearers.push(
        request.headers
        .get(@http.CaseInsensitiveString("Authorization"))
        .unwrap_or(""),
      )
      reply_json(
        conn,
        "{\"url\":\"\{hub}\",\"accessToken\":\"redirect-token\"}",
      )
    }
    with_raw(handler, address => {
      let options = @client.ClientOptions::new(access_token=() => {
        Some("first-token")
      })
      @client.connect("http://\{address}/chat", options~, connection => {
        assert_eq(connection.invoke(add_hub, (20, 22)), 42)
      })
    })
  })
  assert_eq(bearers, ["Bearer first-token"])
}

///|
async test "more than 100 redirects fail" {
  let count = Ref(0)
  let server = @http.Server(@socket.Addr::parse("127.0.0.1:0"), reuse_addr=true)
  let address = server.local_addr().to_string()
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      server.run_forever(allow_failure=true, (_, conn) => {
        count.val += 1
        reply_json(conn, "{\"url\":\"http://\{address}/chat\"}")
      })
    })
    let error = try {
      @client.connect("http://\{address}/chat", _ => ())
      false
    } catch {
      @client.ClientError::TooManyRedirects => true
      _ => false
    }
    assert_true(error)
    assert_eq(count.val, 101)
    group.return_immediately()
  })
  server.close()
}

///|
async test "a silent server times out" {
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    @async.sleep(2000)
    ws.close()
  }
  let closes = []
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(
      skip_negotiation=true,
      keep_alive=@signalr.TimeLimit::milliseconds(50L),
      server_timeout=@signalr.TimeLimit::milliseconds(200L),
      on_close=info => closes.push(info),
    )
    @client.connect("http://\{address}/chat", options~, _ => @async.sleep(400))
  })
  assert_true(closes.length() >= 1)
  assert_true(closes[0].error is Some(text) && text.contains("timeout"))
}

///|
async test "a native WebSocket sends the token in the header" {
  let seen_headers = []
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    seen_headers.push(
      (
        request.path,
        request.headers
        .get(@http.CaseInsensitiveString("Authorization"))
        .unwrap_or(""),
      ),
    )
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    @async.sleep(100)
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(skip_negotiation=true, access_token=() => {
      Some("abc")
    })
    @client.connect("http://\{address}/chat", options~, _ => ())
  })
  assert_eq(seen_headers, [("/chat", "Bearer abc")])
}
