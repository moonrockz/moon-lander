///|
/// A service with the method `work(n)`, which waits 60 ms, the stream
/// `count(n)`, the method `flood(n)`, which sends `n` large messages to the
/// connections in `all`, and the method `ask`, which asks the caller for a
/// result. `log` gets the order of the hub's work. The connect handler waits for
/// `gate`, or 30 ms with no gate.
fn order_service(
  log : Array[String],
  all : Array[@server.Connection],
  causes : Array[@signalr.DisconnectCause],
  gate? : @aqueue.Queue[Unit],
) -> @server.HubService raise {
  let mut contract = @signalr.HubContract::new(@signalr.HubName::parse("order"))
  for name in ["work", "flood"] {
    contract = contract.server(
      @signalr.HubMethod::call(
        @signalr.MethodName::parse(name),
        @signalr.args1(@signalr.int()),
        @signalr.unit(),
      ),
    )
  }
  contract = contract
    .server(
      @signalr.HubMethod::call(
        @signalr.MethodName::parse("ask"),
        @signalr.args0(),
        @signalr.unit(),
      ),
    )
    .server(
      @signalr.HubMethod::stream(
        @signalr.MethodName::parse("count"),
        @signalr.args1(@signalr.int()),
        @signalr.int(),
      ),
    )
  let note = @signalr.MethodName::parse("note")
  let confirm = @signalr.MethodName::parse("confirm")
  let number = (call : @signalr.Call) => {
    @signalr.args1(@signalr.int()).decode(call.arguments)
  }
  @server.HubService::new(
    contract,
    invoke=(connection, call) => {
      match call.target.to_string() {
        "work" => {
          let n = number(call)
          log.push("start \{n}")
          @async.sleep(60)
          log.push("end \{n}")
          None
        }
        "flood" => {
          let text = "x".repeat(100000)
          for n in 0..<number(call) {
            for target in all {
              target.send(note, [Int(n.to_int64()), String(text)])
            }
          }
          None
        }
        _ => {
          let outcome = Some(connection.invoke(confirm, [])) catch {
            @server.ConnectionLost(_) => None
            error => raise error
          }
          log.push(
            match outcome {
              Some(Result(Bool(true))) => "confirmed"
              Some(_) => "refused"
              None => "lost"
            },
          )
          None
        }
      }
    },
    stream=(_, call, emit) => {
      for n in 1..<=number(call) {
        emit(Int(n.to_int64()))
      }
    },
    connected=connection => {
      all.push(connection)
      match gate {
        Some(gate) => gate.get()
        None => @async.sleep(30)
      }
      connection.send(note, [String("welcome")])
      log.push("connected")
    },
    disconnected=(_, cause) => {
      log.push("disconnected")
      causes.push(cause)
    },
  )
}

///|
fn call_text(id : String, target : String, argument : Int32) -> String {
  "{\"type\":1,\"invocationId\":\"\{id}\",\"target\":\"\{target}\",\"arguments\":[\{argument}]}\u{1E}"
}

///|
async fn open_raw(address : String) -> @websocket.Conn {
  let ws = @websocket.Conn::connect("ws://\{address}/order")
  ws.send_text(@signalr.HandshakeRequest::json().to_frame())
  assert_eq(next_text(ws), "{}\u{1E}")
  ws
}

///|
fn order_options(
  parallel_calls~ : @signalr.CountLimit = @signalr.CountLimit::default_parallel_calls(),
) -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/order"),
    parallel_calls~,
  )
}

///|
async test "the connect handler runs first, and the calls run one at a time in order" {
  let log = []
  let causes = []
  with_server(options=order_options(), service=order_service(log, [], causes), (
    address,
    _,
  ) => {
    let ws = open_raw(address)
    ws.send_text(call_text("1", "work", 1) + call_text("2", "work", 2))
    assert_true(next_text(ws).contains("welcome"))
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"1\"}\u{1E}")
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"2\"}\u{1E}")
    ws.send_text("{\"type\":7}\u{1E}")
    while causes.is_empty() {
      @async.sleep(5)
    }
    ws.close()
  })
  assert_eq(log, [
    "connected", "start 1", "end 1", "start 2", "end 2", "disconnected",
  ])
  assert_eq(causes, [ClientClosed(None)])
}

///|
async test "a higher limit runs calls of one connection at the same time" {
  let log = []
  with_server(
    options=order_options(parallel_calls=@signalr.CountLimit::of(2)),
    service=order_service(log, [], []),
    (address, _) => {
      let ws = open_raw(address)
      ws.send_text(call_text("1", "work", 1) + call_text("2", "work", 2))
      for _ in 0..<3 {
        ignore(next_text(ws))
      }
      ws.close()
    },
  )
  assert_eq(log[:3].to_owned(), ["connected", "start 1", "start 2"])
}

///|
async test "a call that waits can be cancelled, and its handler does not run" {
  let log = []
  let gate : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  with_server(
    options=order_options(),
    service=order_service(log, [], [], gate~),
    (address, _) => {
      let ws = open_raw(address)
      ws.send_text(
        call_text("1", "work", 1) +
        call_text("2", "work", 2) +
        "{\"type\":5,\"invocationId\":\"2\"}\u{1E}",
      )
      // The connect handler still runs, so the two calls wait.
      assert_eq(
        next_text(ws),
        "{\"type\":3,\"invocationId\":\"2\",\"error\":\"Invocation canceled by the client.\"}\u{1E}",
      )
      gate.put(())
      assert_true(next_text(ws).contains("welcome"))
      assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"1\"}\u{1E}")
      ws.close()
    },
  )
  assert_false(log.contains("start 2"))
}

///|
async test "a call to one client gives its result or ends with the connection" {
  let log = []
  with_server(options=order_options(), service=order_service(log, [], []), (
    address,
    _,
  ) => {
    let ask = "{\"type\":1,\"invocationId\":\"a\",\"target\":\"ask\",\"arguments\":[]}\u{1E}"
    let ws = open_raw(address)
    ignore(next_text(ws))
    ws.send_text(ask)
    assert_eq(
      next_text(ws),
      "{\"type\":1,\"invocationId\":\"s0\",\"target\":\"confirm\",\"arguments\":[]}\u{1E}",
    )
    ws.send_text("{\"type\":3,\"invocationId\":\"s0\",\"result\":true}\u{1E}")
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"a\"}\u{1E}")
    // The client leaves before it replies.
    ws.send_text(ask)
    ignore(next_text(ws))
    ws.close()
    while !log.contains("disconnected") {
      @async.sleep(5)
    }
  })
  assert_true(log.contains("confirmed"))
  assert_true(log.contains("lost"))
}

///|
async test "a long stream waits for the client and loses no item" {
  with_server(options=order_options(), service=order_service([], [], []), (
    address,
    _,
  ) => {
    let ws = open_raw(address)
    ignore(next_text(ws))
    ws.send_text(
      "{\"type\":4,\"invocationId\":\"s\",\"target\":\"count\",\"arguments\":[3000]}\u{1E}",
    )
    for n in 1..<=3000 {
      assert_eq(
        next_text(ws),
        "{\"type\":2,\"invocationId\":\"s\",\"item\":\{n}}\u{1E}",
      )
    }
    assert_eq(next_text(ws), "{\"type\":3,\"invocationId\":\"s\"}\u{1E}")
    ws.close()
  })
}

///|
async test "a client that does not read is closed, and the others get each message" {
  let causes = []
  let all = []
  with_server(options=order_options(), service=order_service([], all, causes), (
    address,
    _,
  ) => {
    let slow = open_raw(address)
    let healthy = open_raw(address)
    ignore(next_text(healthy))
    while all.length() < 2 {
      @async.sleep(5)
    }
    // The healthy client reads each batch before it asks for the next one, so
    // its queue never holds more than one batch. The slow client reads
    // nothing, so its socket buffers and then its queue become full.
    let mut batches = 0
    while causes.is_empty() {
      batches += 1
      assert_true(batches <= 200)
      healthy.send_text(call_text("\{batches}", "flood", 10))
      for n in 0..<10 {
        assert_true(
          next_text(healthy).has_prefix(
            "{\"type\":1,\"target\":\"note\",\"arguments\":[\{n},",
          ),
        )
      }
      assert_eq(
        next_text(healthy),
        "{\"type\":3,\"invocationId\":\"\{batches}\"}\u{1E}",
      )
    }
    assert_eq(causes, [SlowClient])
    slow.close()
    healthy.close()
  })
}

///|
async test "a message far over the limit closes with an error that names the limit" {
  // Exercise the close diagnostic independently of the wall-clock flush
  // deadline while the client finishes its write on a busy test host.
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/order"),
    clock=ManualClock::new().clock(),
  )
  with_server(options~, service=order_service([], [], []), (address, _) => {
    let ws = open_raw(address)
    ignore(next_text(ws))
    ws.send_text("y".repeat(500000))
    assert_true(
      next_text(ws).contains("the maximum message size is 32768 bytes"),
    )
    ws.close()
  })
}

///|
fn echo_depth_service() -> @server.HubService raise {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("depth")).server(
    @signalr.HubMethod::call(
      @signalr.MethodName::parse("echo"),
      @signalr.args1(@signalr.hub_value()),
      @signalr.hub_value(),
    ),
  )
  @server.HubService::new(contract, invoke=(_, call) => Some(call.arguments[0]))
}

///|
async test "a 16000-level message closes only its connection and leaves other clients healthy" {
  with_server(options=order_options(), service=echo_depth_service(), (
    address,
    _,
  ) => {
    let hostile = open_raw(address)
    let healthy = open_raw(address)
    let deep = "{\"type\":1,\"invocationId\":\"1\",\"target\":\"echo\",\"arguments\":[" +
      "[".repeat(16000) +
      "]".repeat(16000) +
      "]}\u{1E}"
    hostile.send_text(deep)
    assert_true(next_text(hostile).contains("the maximum depth of 64 levels"))
    hostile.close()
    healthy.send_text(call_text("ok", "echo", 1))
    assert_eq(
      next_text(healthy),
      "{\"type\":3,\"invocationId\":\"ok\",\"result\":1}\u{1E}",
    )
    healthy.close()
  })
}

///|
async test "a server enforces a custom max_message_depth" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/order"),
    max_message_depth=@signalr.DepthLimit::levels(8),
  )
  with_server(options~, service=echo_depth_service(), (address, _) => {
    let ws = open_raw(address)
    // Depth 8: root (1) -> arguments (2) -> 6 nested arrays (8).
    let at_limit = "{\"type\":1,\"invocationId\":\"1\",\"target\":\"echo\",\"arguments\":[" +
      "[".repeat(6) +
      "]".repeat(6) +
      "]}\u{1E}"
    ws.send_text(at_limit)
    assert_eq(
      next_text(ws),
      "{\"type\":3,\"invocationId\":\"1\",\"result\":[[[[[[]]]]]]}\u{1E}",
    )
    // Depth 9 exceeds the custom limit of 8.
    let over_limit = "{\"type\":1,\"invocationId\":\"2\",\"target\":\"echo\",\"arguments\":[" +
      "[".repeat(7) +
      "]".repeat(7) +
      "]}\u{1E}"
    ws.send_text(over_limit)
    assert_true(next_text(ws).contains("the maximum depth of 8 levels"))
    ws.close()
  })
}

///|
async test "a call to a client that the server closes ends with the connection" {
  let all = []
  let lost = []
  let ended : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let confirm = @signalr.MethodName::parse("confirm")
  let ask = async fn(connection : @server.Connection) -> Unit {
    ignore(connection.invoke(confirm, [])) catch {
      @server.ConnectionLost(_) => lost.push(connection.connection_id())
      _ => ()
    }
  }
  let service = @server.HubService::new(
    @signalr.HubContract::new(@signalr.HubName::parse("test")),
    invoke=(_, _) => None,
    connected=connection => all.push(connection),
    disconnected=(connection, _) => {
      // The client is gone, so this call does not wait.
      ask(connection)
      ended.put(())
    },
  )
  with_server(options=order_options(), service~, (address, _) => {
    let ws = open_raw(address)
    while all.is_empty() {
      @async.pause()
    }
    let connection : @server.Connection = all[0]
    @async.with_timeout(3000, () => {
      // The session gets the close first, and never handles the call after it.
      connection.close()
      ask(connection)
      ended.get()
    })
    assert_eq(lost.length(), 2)
    ws.close()
  })
}
