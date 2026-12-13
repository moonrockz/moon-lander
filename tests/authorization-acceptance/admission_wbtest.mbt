///|
/// Synthetic credentials are local to this server. The user ID is a lookup
/// key. Neither a connection nor its user ID is itself access evidence.
async test "SignalR admission distinguishes missing identity from a refused resource" {
  let f = reports()
  let caller = f.access()
  let request = @auth.Request::new(f.read, f.atlas)
  let mut current = f.policy([])
  let identity = @signalr.Identity::user(@signalr.UserId::parse("fixture"))
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/reports"),
    authenticate=credentials => {
      guard credentials.token is Some(token) && token.expose() == "fixture" else {
        raise @signalr.AuthRejected("no identity")
      }
      identity
    },
    authorize=person => {
      person == identity && current.decide(caller, request, now=10L).allowed()
    },
  )
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("reports"))
  let server = @server.Server::bind(
    @server.BindAddress::parse("127.0.0.1:0"),
    options,
    @server.HubService::new(contract, invoke=(_, _) => None),
  )
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => server.run())
    async fn negotiate(signed_in : Bool) -> Int32 {
      let headers : Map[@http.CaseInsensitiveString, String] = Map([])
      if signed_in {
        headers[@http.CaseInsensitiveString("Authorization")] = "Bearer fixture"
      }
      let (reply, _) = @http.request_text(
        Post,
        "http://\{server.address()}/reports/negotiate?negotiateVersion=1",
        "",
        headers~,
      )
      reply.code
    }
    assert_eq(negotiate(false), 401)
    assert_eq(negotiate(true), 403)
    current = f.policy([f.grant(f.atlas, f.read)])
    assert_eq(negotiate(true), 200)
    current = Unavailable
    assert_eq(negotiate(true), 403)
    group.return_immediately()
  })
}
