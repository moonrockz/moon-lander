///|
/// A service for clients that do not play by the rules: `quick`, `forever`, which
/// ignores a cancellation for a while, `take`, which reads one upload item, and
/// `flood`, which sends large messages to the caller until its queue is full.
fn hostile_service(log : Array[String]) -> @server.HubService raise {
  let mut contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
  for name in ["quick", "forever", "take"] {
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
    invoke=(connection, call) => {
      match call.target.to_string() {
        "forever" => {
          log.push("forever")
          @async.sleep(60000)
        }
        "take" => ignore(connection.read_upload(call.stream_ids[0]))
        _ => ()
      }
      None
    },
    connected=_ => log.push("connected"),
    disconnected=(_, cause) => {
      log.push(
        match cause {
          ProtocolViolation(_) => "violation"
          SlowClient => "slow"
          ServerStopped => "stopped"
          ClientClosed(_) => "closed"
          _ => "other"
        },
      )
    },
  )
}

///|
fn hostile_options(time? : ManualClock) -> @server.ServerOptions raise {
  let path = @signalr.EndpointPath::parse("/test")
  match time {
    Some(time) => @server.ServerOptions::new(path, clock=time.clock())
    None => @server.ServerOptions::new(path)
  }
}

///|
async test "a connection that ends right after its connect handler gets its disconnect handler" {
  // The connect handler closes its own connection, so the close is in the queue of
  // the session before the end of the handler.
  let log = []
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test"))
  let service = @server.HubService::new(
    contract,
    invoke=(_, _) => None,
    connected=connection => {
      connection.close(error="not today")
      log.push("connected")
    },
    disconnected=(_, cause) => {
      log.push(
        if cause is ClosedByServer {
          "closed by server"
        } else {
          "other"
        },
      )
    },
  )
  with_server(options=hostile_options(), service~, (address, _) => {
    let ws = connect_test(address)
    assert_eq(next_text(ws), "{\"type\":7,\"error\":\"not today\"}\u{1E}")
    ws.close()
    while log.length() < 2 {
      @async.sleep(1)
    }
  })
  assert_eq(log, ["connected", "closed by server"])
}

///|
async test "one WebSocket message with thousands of hub messages" {
  with_server(options=hostile_options(), service=hostile_service([]), (
    address,
    _,
  ) => {
    let ws = connect_test(address)
    let calls = StringBuilder()
    for n in 0..<3000 {
      calls.write_string(invocation("call-\{n}", "quick"))
    }
    ws.send_text(calls.to_string())
    for n in 0..<3000 {
      assert_eq(
        next_text(ws),
        "{\"type\":3,\"invocationId\":\"call-\{n}\"}\u{1E}",
      )
    }
    ws.close()
  })
}

///|
/// A client that sends upload items without an end. Gives the number of items that
/// the server took in 300 ms.
async fn flood_upload(ws : @websocket.Conn, stream : String) -> Int32 {
  let sent = Ref(0)
  let item = "{\"type\":2,\"invocationId\":\"\{stream}\",\"item\":\"\{"x".repeat(30000)}\"}\u{1E}"
  let ended : Unit? = @async.with_timeout_opt(300, () => {
    for ;; {
      ws.send_text(item)
      sent.val += 1
    }
  })
  ignore(ended)
  sent.val
}

///|
async test "upload items wait for their handler, and not in the memory" {
  with_server(options=hostile_options(), service=hostile_service([]), (
    address,
    _,
  ) => {
    let ws = connect_test(address)
    ws.send_text(
      "{\"type\":1,\"invocationId\":\"1\",\"target\":\"forever\",\"arguments\":[],\"streamIds\":[\"u\"]}\u{1E}",
    )
    // At most 64 parts and the socket buffers hold items.
    let count = flood_upload(ws, "u")
    assert_true(count < 600, msg="the server took \{count} items")
    ws.close()
  })
}

///|
async test "items of a call that ended are dropped, and the connection stays open" {
  with_server(options=hostile_options(), service=hostile_service([]), (
    address,
    _,
  ) => {
    let ws = connect_test(address)
    ws.send_text(
      "{\"type\":1,\"invocationId\":\"1\",\"target\":\"quick\",\"arguments\":[],\"streamIds\":[\"u\"]}\u{1E}",
    )
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"1\"}\u{1E}")
    for n in 0..<500 {
      ws.send_text("{\"type\":2,\"invocationId\":\"u\",\"item\":\{n}}\u{1E}")
    }
    ws.send_text(invocation("2", "quick"))
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"2\"}\u{1E}")
    ws.close()
  })
}

///|
async test "too many open upload streams close the connection" {
  let log = []
  with_server(options=hostile_options(), service=hostile_service(log), (
    address,
    _,
  ) => {
    let ws = connect_test(address)
    let calls = StringBuilder()
    for n in 0..<1100 {
      calls.write_string(
        "{\"type\":1,\"target\":\"quick\",\"arguments\":[],\"streamIds\":[\"u\{n}\"]}\u{1E}",
      )
    }
    ws.send_text(calls.to_string())
    assert_true(next_text(ws).contains("too many open upload streams"))
    ws.close()
    while !log.contains("violation") {
      @async.sleep(1)
    }
  })
}

///|
async test "a client that reads nothing cannot hold the stop past the drain limit" {
  let log = []
  let mut connection : @server.Connection? = None
  let note = @signalr.MethodName::parse("note")
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("test")).server(
    @signalr.HubMethod::call(
      @signalr.MethodName::parse("forever"),
      @signalr.args0(),
      @signalr.unit(),
    ),
  )
  let service = @server.HubService::new(
    contract,
    invoke=(_, _) => {
      log.push("running")
      @async.sleep(60000)
      None
    },
    connected=opened => connection = Some(opened),
    disconnected=(_, _) => log.push("disconnected"),
  )
  with_server(options=hostile_options(), service~, (address, server) => {
    let ws = connect_test(address)
    ws.send_text(invocation("1", "forever"))
    while !log.contains("running") {
      @async.sleep(1)
    }
    // Fill the socket buffers, so the session cannot write its Close message.
    let text : Array[@signalr.HubValue] = [String("x".repeat(100000))]
    for _ in 0..<100 {
      connection.unwrap().send(note, text)
    }
    let started = @async.now()
    let report = server.stop(drain_limit=@signalr.TimeLimit::milliseconds(200L))
    assert_eq(report, { connections: 1, cancelled: 1, })
    let took = @async.now() - started
    // The limit, the grace time and the flush time, and not the client timeout of
    // 30 seconds.
    assert_true(took < 4000L, msg="the stop took \{took} ms")
    assert_eq(log, ["running", "disconnected"])
    ws.close()
  })
}

///|
async test "a busy hub does not take the Pings of its client for silence" {
  let time = ManualClock::new()
  let log = []
  with_server(options=hostile_options(time~), service=hostile_service(log), (
    address,
    _,
  ) => {
    let ws = connect_test(address)
    // One call runs, and more calls wait than the session reads ahead.
    let calls = StringBuilder()
    calls.write_string(invocation("first", "forever"))
    for n in 0..<1100 {
      calls.write_string(invocation("call-\{n}", "quick"))
    }
    ws.send_text(calls.to_string())
    @async.with_task_group(group => {
      let pinger : @async.Task[Unit] = group.spawn(
        no_wait=true,
        allow_failure=true,
        () => {
          for ;; {
            ws.send_text("{\"type\":6}\u{1E}")
          }
        },
      )
      while !log.contains("forever") {
        @async.sleep(1)
      }
      @async.sleep(100)
      time.advance(60000L)
      pinger.cancel()
    })
    assert_false(log.contains("other"))
    ws.close()
  })
}
