///|
/// A hub with the method `echo(text)`. `log` gets each end of a connection.
fn echo_hub(log : Array[String]) -> @hubs.Hub raise {
  let echo : @signalr.HubMethod[String, String] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("echo"),
    @signalr.args1(@signalr.string()),
    @signalr.string(),
  )
  @hubs.bind(
    @signalr.HubContract::new(@signalr.HubName::parse("echo")).server(echo),
  )
  .on(echo, (_, text) => text)
  .on_disconnected((_, cause) => {
    log.push(if cause is ServerStopped { "server stopped" } else { "other" })
  })
  .build()
}

///|
/// Run a host with the hub service `hub` on `address`. `command` gets the
/// running hub and the host context.
async fn run_host(
  address : String,
  log : Array[String],
  command : async (@hubs_hosting.HostedHub, @lander_hosting.Context[Unit]) -> Unit,
  logger? : &@logging.Logger,
) -> @lander_hosting.RunOutcome {
  @hubs_hosting.with_hubs(hubs => {
    let hosted : Ref[@hubs_hosting.HostedHub?] = Ref(None)
    let host = @lander_hosting.builder(
        @lander_core.AppName::parse("hub-host"),
        [],
      )
      |> @hubs_hosting.hub_service(
        hubs,
        "hub",
        @server.BindAddress::parse(address),
        @server.ServerOptions::new(@signalr.EndpointPath::parse("/echo")),
        echo_hub(log),
        logger?,
        started=hub => hosted.val = Some(hub),
      )
      |> @lander_hosting.build(_ => ())
    @lander_hosting.run(host, context => command(hosted.val.unwrap(), context))
  })
}

///|
async fn next_text(ws : @websocket.Conn) -> String {
  @utf8.decode(ws.recv().read_all()).trim_end(chars="\u{1E}").to_owned()
}

///|
async fn open(address : String) -> @websocket.Conn {
  let ws = @websocket.Conn::connect("ws://\{address}/echo")
  ws.send_text(@signalr.HandshakeRequest::json().to_frame())
  assert_eq(next_text(ws), "{}")
  ws.send_text(
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"echo\",\"arguments\":[\"hi\"]}\u{1E}",
  )
  assert_eq(
    next_text(ws),
    "{\"type\":3,\"invocationId\":\"1\",\"result\":\"hi\"}",
  )
  ws
}

///|
async test "a stop request closes each client and runs each disconnect handler" {
  let log = []
  let memory = @logging.MemoryLogger::new()
  let clients = []
  let outcome = run_host("127.0.0.1:0", log, logger=memory, (hub, context) => {
    clients.push(open(hub.address()))
    clients.push(open(hub.address()))
    context.lifetime.stop_application()
  })
  assert_true(outcome.stop_reason() is Requested)
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(log, ["server stopped", "server stopped"])
  for ws in clients {
    assert_eq(next_text(ws), "{\"type\":7,\"allowReconnect\":true}")
    ws.close()
  }
  let lines = memory.events().map(event => event.message())
  assert_true(lines[0].contains("listens on 127.0.0.1:"))
  assert_true(
    lines[lines.length() - 1].contains("with 2 connections and 0 cancelled"),
  )
}

///|
async test "a port in use fails the start and names the service and the address" {
  let other = @http.Server(@socket.Addr::parse("127.0.0.1:0"))
  let address = other.local_addr().to_string()
  let outcome = run_host(address, [], (_, _) => ())
  other.close()
  guard outcome.stop_reason() is StartFailed(error) else {
    fail("expected a failed start")
  }
  let message = match error {
    @hubs_hosting.HubStartError::BindFailed(service~, ..) as failed => {
      assert_eq(service.to_string(), "hub")
      failed.message()
    }
    _ => fail("expected a bind failure")
  }
  assert_true(message.contains("'hub'"))
  assert_true(message.contains(address))
}

///|
async test "a cancelled program still drains its hub, as a signal under Moonrun does" {
  let log = []
  let clients = []
  let connected : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(group => {
    let program = group.spawn(no_wait=true, allow_failure=true, () => {
      ignore(
        run_host("127.0.0.1:0", log, (hub, _) => {
          clients.push(open(hub.address()))
          connected.put(())
          @async.sleep(60000)
        }),
      )
    })
    connected.get()
    program.cancel()
    assert_eq(next_text(clients[0]), "{\"type\":7,\"allowReconnect\":true}")
    program.wait() catch {
      _ => ()
    }
  })
  assert_eq(log, ["server stopped"])
  clients[0].close()
}
