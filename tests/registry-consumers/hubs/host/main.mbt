///|
/// Host one hub, call it one time over a WebSocket, and stop the host.
async fn main {
  let double : @signalr.HubMethod[Int32, Int32] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("double"),
    @signalr.args1(@signalr.int()),
    @signalr.int(),
  )
  let hub = @hubs.bind(
      @signalr.HubContract::new(@signalr.HubName::parse("numbers")).server(
        double,
      ),
    )
    .on(double, (_, n) => 2 * n)
    .build()
  let outcome = @hubs_hosting.with_hubs(hubs => {
    let running : Ref[@hubs_hosting.HostedHub?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("consumer"), [])
      |> @hubs_hosting.hub_service(
        hubs,
        "numbers",
        @server.BindAddress::parse("127.0.0.1:0"),
        @server.ServerOptions::new(@signalr.EndpointPath::parse("/numbers")),
        hub,
        started=hosted => running.val = Some(hosted),
      )
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => {
      let address = running.val.unwrap().address()
      let ws = @websocket.Conn::connect("ws://\{address}/numbers")
      ws.send_text(@signalr.HandshakeRequest::json().to_frame())
      assert_eq(ws.recv().text.read_all(), "{}\u{1E}")
      ws.send_text(
        "{\"type\":1,\"invocationId\":\"1\",\"target\":\"double\",\"arguments\":[21]}\u{1E}",
      )
      assert_eq(
        ws.recv().text.read_all(),
        "{\"type\":3,\"invocationId\":\"1\",\"result\":42}\u{1E}",
      )
      ws.close()
    })
  })
  assert_true(outcome.stop_reason() is Completed)
  println("ok")
}
