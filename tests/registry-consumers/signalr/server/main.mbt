///|
/// Bind a server to a free port, negotiate one connection, and stop the server.
async fn main {
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("empty"))
  let server = @library.Server::bind(
    @library.BindAddress::parse("127.0.0.1:0"),
    @library.ServerOptions::new(@signalr.EndpointPath::parse("/empty")),
    @library.HubService::new(contract, invoke=(_, _) => None),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    let (response, body) = @http.request_text(
      Post,
      "http://\{server.address()}/empty/negotiate?negotiateVersion=1",
      "",
    )
    assert_eq(response.code, 200)
    assert_true(@signalr.NegotiateResponse::parse(body.text()) is Connection(_))
    assert_eq(server.stop(), { connections: 0, cancelled: 0, })
    group.return_immediately()
  })
  println("ok")
}
