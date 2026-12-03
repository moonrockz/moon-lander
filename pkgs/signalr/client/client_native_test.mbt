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
  stream_ended : Ref[Bool]
  /// Gets a value when `slow` runs.
  slow_started : @async.Queue[Unit]
  /// Ends the wait of `slow`.
  slow_release : @async.Queue[Unit]
  /// Gets true when `slow` completes, and false when it is cancelled.
  slow_end : @async.Queue[Bool]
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
          let completed = Ref(false)
          defer ignore(
            seen.slow_end.try_put(completed.val) catch {
              _ => false
            },
          )
          seen.slow_started.put(())
          seen.slow_release.get()
          completed.val = true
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
        seen.stream_ended.val = true
      }
      for n in 1..<=count {
        emit(Int(n.to_int64()))
        @async.sleep(20)
      }
    },
  )
}

///|
async fn with_hub(seen : Seen, body : async (@client.HubUrl) -> Unit) -> Unit {
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    @server.ServerOptions::new(@signalr.EndpointPath::parse("/test")),
    test_service(seen),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    body(@client.HubUrl::parse("http://\{server.address()}/test"))
    group.return_immediately()
  })
}

///|
fn new_seen() -> Seen {
  {
    logs: [],
    stream_ended: Ref(false),
    slow_started: @async.Queue(kind=Unbounded),
    slow_release: @async.Queue(kind=Unbounded),
    slow_end: @async.Queue(kind=Unbounded),
  }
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
      // The server sends both calls before the Completion.
      connection.invoke(greet, ())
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
      seen.stream_ended.val = false
      let some = []
      let third : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      @async.with_task_group(group => {
        let task = group.spawn(() => {
          connection.stream(ticks, 1000, item => {
            some.push(item)
            if item == 3 {
              third.put(())
            }
          })
        })
        third.get()
        task.cancel()
      })
      let count = some.length()
      // The server stops the stream, and later items are ignored.
      while !seen.stream_ended.val {
        @async.sleep(1)
      }
      assert_eq(connection.invoke(add_hub, (1, 1)), 2)
      assert_eq(some.length(), count)
      assert_true(count < 1000)
    })
  })
}

///|
/// Start `slow` and cancel the calling task. When the client sends no cancellation
/// (`cancels` is false), let `slow` complete. Gives true when the server ran it to its
/// end.
async fn cancel_slow(
  seen : Seen,
  connection : @client.HubConnection,
  cancels~ : Bool,
) -> Bool {
  @async.with_task_group(group => {
    let task = group.spawn(() => connection.invoke(slow, ()))
    seen.slow_started.get()
    task.cancel()
  })
  if cancels {
    // The server cancels `slow`, which nothing else ends.
    return seen.slow_end.get()
  }
  // A wrong CancelInvocation would be on the wire before this message. The log itself
  // waits behind `slow`, so give the server time to read both.
  connection.send(log, "after the cancel")
  @async.sleep(50)
  seen.slow_release.put(())
  seen.slow_end.get()
}

///|
async test "a .NET 10 server gets no CancelInvocation for an invocation" {
  let seen = new_seen()
  with_hub(seen, hub => {
    @client.connect(hub, connection => {
      assert_true(cancel_slow(seen, connection, cancels=false))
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
      assert_false(cancel_slow(seen, connection, cancels=true))
      assert_eq(connection.invoke(add_hub, (1, 1)), 2)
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
      @client.connect(@client.HubUrl::parse("http://\{address}/chat"), _ => ())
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
      @client.connect(
        @client.HubUrl::parse("http://\{address}/chat"),
        options~,
        _ => (),
      )
      None
    } catch {
      @client.ClientError::HandshakeFailed(text) => Some(text)
      _ => None
    }
    assert_eq(error, Some("no json"))
  })
}

///|
async test "a deep negotiate response fails without overflowing the stack" {
  let deep = "{\"connectionId\":\"c1\",\"negotiateVersion\":0,\"availableTransports\":[],\"extra\":" +
    "[".repeat(16000) +
    "]".repeat(16000) +
    "}"
  with_raw((_, conn) => reply_json(conn, deep), address => {
    let error = try {
      @client.connect(@client.HubUrl::parse("http://\{address}/chat"), _ => ())
      None
    } catch {
      @client.ClientError::NegotiateFailed(text) => Some(text)
      _ => None
    }
    assert_true(
      error is Some(text) && text.contains("the maximum depth of 64 levels"),
    )
  })
}

///|
async test "a deep message from the server closes the client cleanly" {
  let closed : @async.Queue[@client.CloseInfo] = @async.Queue(kind=Unbounded)
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    let deep = "{\"type\":1,\"target\":\"note\",\"arguments\":[" +
      "[".repeat(16000) +
      "]".repeat(16000) +
      "]}\u{1E}"
    ws.send_text(deep)
    ignore(ws.recv().read_all()) catch {
      _ => ()
    }
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(skip_negotiation=true, on_close=info => {
      ignore(closed.try_put(info)) catch {
        _ => ()
      }
    })
    @client.connect(@client.HubUrl::parse("http://\{address}/chat"), options~, _ => {
      let info = closed.get()
      assert_true(
        info.error is Some(text) &&
        text.contains("the maximum depth of 64 levels"),
      )
      assert_eq(info.allow_reconnect, false)
    })
  })
}

///|
async test "a client with max_message_size closes on a larger frame" {
  let closed : @async.Queue[@client.CloseInfo] = @async.Queue(kind=Unbounded)
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    ws.send_text(
      "{\"type\":1,\"target\":\"note\",\"arguments\":[\"" +
      "x".repeat(200) +
      "\"]}\u{1E}",
    )
    ignore(ws.recv().read_all()) catch {
      _ => ()
    }
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(
      skip_negotiation=true,
      max_message_size=@signalr.SizeLimit::bytes(64),
      on_close=info => ignore(closed.try_put(info)) catch { _ => () },
    )
    @client.connect(@client.HubUrl::parse("http://\{address}/chat"), options~, _ => {
      let info = closed.get()
      assert_true(
        info.error is Some(text) &&
        text.contains("the maximum message size is 64 bytes"),
      )
    })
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
        Some(@signalr.AccessToken::parse("first-token"))
      })
      @client.connect(
        @client.HubUrl::parse("http://\{address}/chat"),
        options~,
        connection => assert_eq(connection.invoke(add_hub, (20, 22)), 42),
      )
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
      @client.connect(@client.HubUrl::parse("http://\{address}/chat"), _ => ())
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
async test "a silent server times out after 30 seconds, and the WebSocket ends" {
  let ended : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let pings = Ref(0)
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    try {
      for ;; {
        if @utf8.decode(ws.recv().read_all()) == "{\"type\":6}\u{1E}" {
          pings.val += 1
        }
      }
    } catch {
      _ => ended.put(())
    }
  }
  let closes = []
  let time = ManualClock::new()
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(
      skip_negotiation=true,
      clock=time.clock(),
      on_close=info => closes.push(info),
    )
    @client.connect(@client.HubUrl::parse("http://\{address}/chat"), options~, _ => {
      time.advance(29750L)
      assert_eq(closes, [])
      time.advance(500L)
      // The client ends the WebSocket while the body still runs.
      ended.get()
    })
  })
  assert_eq(closes.length(), 1)
  assert_true(closes[0].error is Some(text) && text.contains("timeout"))
  assert_eq(pings.val, 1)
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
      Some(@signalr.AccessToken::parse("abc"))
    })
    @client.connect(@client.HubUrl::parse("http://\{address}/chat"), options~, _ => {
      ()
    })
  })
  assert_eq(seen_headers, [("/chat", "Bearer abc")])
}

///|
async test "a stop ends a send that the WebSocket does not take" {
  let release : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let handler = async fn(
    request : @http.RequestHeader,
    conn : @http.ServerConnection,
  ) -> Unit {
    let ws = @websocket.Conn::from_http_server(request, conn)
    ignore(ws.recv().read_all())
    ws.send_text("{}\u{1E}")
    // Read nothing more, so the socket buffers fill.
    release.get()
    ws.close()
  }
  with_raw(handler, address => {
    let options = @client.ClientOptions::new(skip_negotiation=true)
    let hub = @client.HubUrl::parse("http://\{address}/chat")
    let ended = Ref(false)
    @client.connect(hub, options~, connection => {
      @async.with_task_group(group => {
        group.spawn_bg(() => {
          connection.send(log, "x".repeat(40000000)) catch {
            @client.ClientError::Disconnected(..) => ended.val = true
            error => raise error
          }
        })
        // The send waits for the writer now.
        for _ in 0..<20 {
          @async.pause()
        }
        connection.stop()
      })
      release.put(())
    })
    assert_true(ended.val)
  })
}
