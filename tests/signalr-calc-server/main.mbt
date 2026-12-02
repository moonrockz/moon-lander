///|
/// A small hub server for the SignalR smoke and policy tests. It serves the hub
/// `calc` at `/calc` with `add(a, b)`, `echo(text)` and the stream
/// `counter(n)`. The first argument is the bind address; the default is
/// `127.0.0.1:5000`. It writes `listening <address>` when it is ready.
async fn main {
  let args = @env.args()
  let address = if args.length() > 1 { args[1] } else { "127.0.0.1:5000" }
  let add : @signalr.HubMethod[(Int32, Int32), Int32] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("add"),
    @signalr.args2(@signalr.int(), @signalr.int()),
    @signalr.int(),
  )
  let echo : @signalr.HubMethod[String, String] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("echo"),
    @signalr.args1(@signalr.string()),
    @signalr.string(),
  )
  let counter : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::stream(
    @signalr.MethodName::parse("counter"),
    @signalr.args1(@signalr.int()),
    @signalr.int(),
  )
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("calc"))
    .server(add)
    .server(echo)
    .server(counter)
  let service = @server.HubService::new(
    contract,
    invoke=(_, call) => {
      if call.target == add.name() {
        let (a, b) = add.arguments().decode(call.arguments)
        Some(add.result().encode(a + b))
      } else {
        let text = echo.arguments().decode(call.arguments)
        Some(echo.result().encode(text))
      }
    },
    stream=(_, call, emit) => {
      let count = counter.arguments().decode(call.arguments)
      for n in 1..<=count {
        emit(counter.result().encode(n))
      }
    },
  )
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
  )
  let server = @server.Server::bind(
    @server.BindAddress::parse(address),
    options,
    service,
  ) catch {
    error => {
      println("bind failed: \{error}")
      @env.exit(1)
      return
    }
  }
  println("listening \{server.address()}")
  // A failed server ends the program with a failure.
  server.run()
}
