///|
/// The client driver of the SignalR compatibility suite with the Moon-Lander
/// client (openspec add-signalr-hubs, group 7), for native, Node.js and Bun.
///
/// Arguments: the hub URL, the URL of the hub with a client timeout of 3 seconds,
/// the server (`moon-lander`, `net10` or `net11`), a text that is unique for
/// this run, and the scenario IDs. The program writes `pass <id>` or
/// `fail <id>: <reason>` for each scenario, and fails when one fails.
async fn main {
  let args = arguments()
  let run : Run = {
    hub: @client.HubUrl::parse(args[0]),
    short: @client.HubUrl::parse(args[1]),
    peer: match args[2] {
      "moon-lander" => MoonLander
      "net10" => DotNet10
      "net11" => DotNet11
      other => abort("unknown server \{other}")
    },
    key: args[3],
  }
  let mut failed = false
  for id in args[4:] {
    let reason = try {
      match @async.with_timeout_opt(15000, () => run.scenario(id)) {
        Some(_) => None
        None => Some("no end in 15 seconds")
      }
    } catch {
      error => Some(error.to_string())
    }
    match reason {
      None => println("pass \{id}")
      Some(text) => {
        failed = true
        println("fail \{id}: \{text}")
      }
    }
  }
  exit(if failed { 1 } else { 0 })
}

///|
priv struct Run {
  hub : @client.HubUrl
  short : @client.HubUrl
  peer : @signalr.PeerProfile
  key : String
}

///|
/// Fail when `found` is not `expected`.
fn[T : Eq + @debug.Debug] expect(found : T, expected : T) -> Unit raise {
  guard found == expected else {
    fail(
      "found \{@debug.to_string(found)}, expected \{@debug.to_string(expected)}",
    )
  }
}

///|
/// Connect as `user`, or with no token for an empty text.
async fn[X] Run::connect(
  self : Run,
  user : String,
  body : async (@client.HubConnection) -> X,
) -> X {
  let options = if user.is_empty() {
    @client.ClientOptions::new(peer=self.peer)
  } else {
    @client.ClientOptions::new(peer=self.peer, access_token=() => {
      Some(@signalr.AccessToken::parse(user))
    })
  }
  @client.connect(self.hub, options~, body)
}

///|
/// A connection and the notes that it got.
priv struct Member {
  connection : @client.HubConnection
  notes : Array[String]
}

///|
/// Run `body` with three connections: two of the user `ana-<key>`, and one of
/// `bob-<key>`.
async fn Run::with_three(
  self : Run,
  body : async (Member, Member, Member) -> Unit,
) -> Unit {
  let open = async fn(user : String, body : async (Member) -> Unit) -> Unit {
    self.connect("\{user}-\{self.key}", connection => {
      let notes = []
      connection.on(@contract.note, text => notes.push(text))
      // The connect handler of the server ran before this call.
      ignore(connection.invoke(@contract.add, (0, 0)))
      body({ connection, notes, })
    })
  }
  open("ana", a => open("ana", b => open("bob", c => body(a, b, c))))
}

///|
/// Wait until each member got its notes, and no more.
async fn expect_notes(members : Array[(Member, Array[String])]) -> Unit {
  for _ in 0..<200 {
    if members.iter().all(entry => entry.0.notes.length() >= entry.1.length()) {
      break
    }
    @async.sleep(10)
  }
  // A note for the wrong connection has the time to arrive.
  @async.sleep(100)
  for entry in members {
    expect(entry.0.notes, entry.1)
  }
}

///|
/// Wait until the server has `text`.
async fn expect_seen(connection : @client.HubConnection, text : String) -> Unit {
  for _ in 0..<200 {
    if connection.invoke(@contract.was_seen, text) {
      return
    }
    @async.sleep(10)
  }
  fail("the server did not see \{text}")
}

///|
/// The text of the hub error that `run` raises.
async fn hub_error(run : async () -> Unit) -> String {
  try {
    run()
    fail("the call completed with no error")
  } catch {
    @signalr.HubError(text) => text
    error => raise error
  }
}

///|
fn sample() -> @contract.Sample raise {
  {
    user_name: "ana é 😀",
    priority: High,
    data: b"\x00\x01\xfe\xff",
    sent_at: @signalr.Timestamp::parse("2026-12-01T10:15:00.1234567Z"),
    total: 9007199254740991L,
    grid: [[1, 2], [], [-3]],
  }
}

///|
/// Connect to `hub`, run `body`, and wait until the connection ends.
async fn Run::close_info(
  _self : Run,
  hub : @client.HubUrl,
  options : @client.ClientOptions,
  body : async (@client.HubConnection) -> Unit,
) -> @client.CloseInfo {
  let closes = []
  let options = options.with_on_close(info => closes.push(info))
  @client.connect(hub, options~, connection => {
    body(connection)
    while closes.is_empty() {
      @async.sleep(10)
    }
  })
  closes[0]
}

///|
async fn Run::scenario(self : Run, id : String) -> Unit {
  match id {
    "invoke" =>
      self.connect("", connection => {
        expect(connection.invoke(@contract.add, (2, 3)), 5)
      })
    "send" =>
      self.connect("", connection => {
        let text = "log-\{self.key}"
        connection.send(@contract.log, text)
        expect_seen(connection, text)
      })
    "server-stream" =>
      self.connect("", connection => {
        let items = []
        connection.stream(@contract.counter, 200, item => items.push(item))
        expect(items, Array::makei(200, i => i + 1))
      })
    "upload-stream" =>
      self.connect("", connection => {
        let numbers = @client.Upload::new(@signalr.int(), emit => {
          for n in 1..<=200 {
            emit(n)
          }
        })
        expect(connection.invoke(@contract.sum, 5, uploads=[numbers]), 20105)
      })
    "stream-cancel" =>
      self.connect("", connection => {
        let text = "stream-\{self.key}"
        let items = []
        @async.with_task_group(group => {
          let task = group.spawn(no_wait=true, allow_failure=true, () => {
            connection.stream(@contract.endless, text, item => items.push(item))
          })
          while items.length() < 3 {
            @async.sleep(5)
          }
          task.cancel()
        })
        expect_seen(connection, text)
      })
    "regular-cancel" =>
      self.connect("", connection => {
        let text = "call-\{self.key}"
        @async.with_task_group(group => {
          let task = group.spawn(no_wait=true, allow_failure=true, () => {
            connection.invoke(@contract.slow, text)
          })
          @async.sleep(100)
          task.cancel()
        })
        expect_seen(connection, text)
      })
    "others" =>
      self.with_three((a, b, c) => {
        let text = "others-\{self.key}"
        a.connection.invoke(@contract.to_others, text)
        expect_notes([(a, []), (b, [text]), (c, [text])])
      })
    "group" =>
      self.with_three((a, b, c) => {
        let room = "group-\{self.key}"
        a.connection.invoke(@contract.join, room)
        b.connection.invoke(@contract.join, room)
        c.connection.invoke(@contract.to_group, (room, "hi"))
        expect_notes([(a, ["hi"]), (b, ["hi"]), (c, [])])
      })
    "others-in-group" =>
      self.with_three((a, b, c) => {
        let room = "room-\{self.key}"
        a.connection.invoke(@contract.join, room)
        b.connection.invoke(@contract.join, room)
        a.connection.invoke(@contract.to_others_in_group, (room, "hi"))
        expect_notes([(a, []), (b, ["hi"]), (c, [])])
      })
    "user" =>
      self.with_three((a, b, c) => {
        c.connection.invoke(@contract.to_user, ("ana-\{self.key}", "hi"))
        expect_notes([(a, ["hi"]), (b, ["hi"]), (c, [])])
      })
    "client-result" =>
      self.connect("", connection => {
        connection.on_call(@contract.confirm, _ => true)
        expect(connection.invoke(@contract.ask, ()), true)
      })
    "payload-round-trip" =>
      self.connect("", connection => {
        expect(connection.invoke(@contract.echo, sample()), sample())
      })
    "payload-from-server" =>
      self.connect("", connection => {
        let samples = []
        connection.on(@contract.receive_sample, value => samples.push(value))
        connection.invoke(@contract.send_sample, sample())
        while samples.is_empty() {
          @async.sleep(5)
        }
        expect(samples, [sample()])
      })
    "invalid-arguments" =>
      self.connect("", connection => {
        let wrong : @signalr.HubMethod[(String, Int32), Int32] = @signalr.HubMethod::call(
          @contract.add.name(),
          @signalr.args2(@signalr.string(), @signalr.int()),
          @signalr.int(),
        )
        let text = hub_error(() => ignore(connection.invoke(wrong, ("x", 1))))
        guard text.contains("add") else { fail("unexpected error: \{text}") }
        // The connection stays open.
        expect(connection.invoke(@contract.add, (1, 1)), 2)
      })
    "unknown-method" =>
      self.connect("", connection => {
        let missing : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
          @signalr.MethodName::parse("missing"),
          @signalr.args0(),
          @signalr.unit(),
        )
        let text = hub_error(() => connection.invoke(missing, ()))
        guard text.contains("missing") else {
          fail("unexpected error: \{text}")
        }
        expect(connection.invoke(@contract.add, (1, 1)), 2)
      })
    "keep-alive-timeout" => {
      // The server sends no Ping, so the client ends the connection after its
      // server timeout of 1 second.
      let close = self.close_info(
        self.short,
        @client.ClientOptions::new(
          keep_alive=@signalr.TimeLimit::milliseconds(300L),
          server_timeout=@signalr.TimeLimit::seconds(1),
        ),
        _ => (),
      )
      guard close.error is Some(text) && text.contains("timeout") else {
        fail("unexpected close: \{@debug.to_string(close)}")
      }
    }
    "close-reconnect" => {
      // The client sends its Pings too late, so the server ends the connection
      // after its client timeout of 3 seconds. ASP.NET Core starts that time with
      // the first Ping.
      let close = self.close_info(
        self.short,
        @client.ClientOptions::new(keep_alive=@signalr.TimeLimit::seconds(5)),
        _ => (),
      )
      guard close is { error: Some(_), allow_reconnect: true, } else {
        fail("unexpected close: \{@debug.to_string(close)}")
      }
    }
    "server-stop" => {
      let close = self.close_info(self.hub, @client.ClientOptions::new(), connection => {
        connection.invoke(@contract.shutdown, ())
      })
      expect(close, { error: None, allow_reconnect: true, })
    }
    "mute-server" => {
      // The server accepts the WebSocket and never answers the handshake.
      let options = @client.ClientOptions::new(
        handshake_timeout=@signalr.TimeLimit::milliseconds(300L),
      )
      let text = @client.connect(self.short, options~, _ => "connected") catch {
        @client.ClientError::HandshakeFailed(text) => text
        error => raise error
      }
      guard text.contains("in time") else { fail("unexpected end: \{text}") }
    }
    "quiet-server" => {
      // The server answers the handshake and is silent then. The connection ends
      // after the server timeout, and `connect` returns.
      let close = self.close_info(
        self.hub,
        @client.ClientOptions::new(
          server_timeout=@signalr.TimeLimit::milliseconds(300L),
        ),
        _ => (),
      )
      guard close.error is Some(text) && text.contains("timeout") else {
        fail("unexpected close: \{@debug.to_string(close)}")
      }
    }
    "cancel-silent-call" =>
      // A cancelled call and a cancelled body end, also when the server is silent.
      @client.connect(self.hub, connection => {
        @async.with_task_group(group => {
          let task = group.spawn(no_wait=true, allow_failure=true, () => {
            connection.invoke(@contract.slow, "x")
          })
          @async.sleep(50)
          task.cancel()
          task.wait() catch {
            _ => ()
          }
        })
      })
    _ => fail("this driver has no code for the scenario")
  }
}
