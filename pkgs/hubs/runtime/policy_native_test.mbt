///|
async test "a refused method and a refused connection, from the Moon-Lander client" {
  let secret : @signalr.HubMethod[Unit, String] = @signalr.HubMethod::call(
    name("secret"),
    @signalr.args0(),
    @signalr.string(),
  )
  let calls = Ref(0)
  let hub = @hubs.bind(
      @signalr.HubContract::new(@signalr.HubName::parse("test")).server(secret),
    )
    .on(
      secret,
      (context, _) => {
        calls.val += 1
        "for \{context.user_id().unwrap()}"
      },
      policy=identity => identity.user_id() is Some(_),
    )
    .build()
  @actors.scope(scope => {
    let running = @hub_runtime.HubRuntime::start(scope, hub)
    let options = @server.ServerOptions::new(
      @signalr.EndpointPath::parse("/test"),
      authenticate=credentials => {
        match credentials.token {
          Some(token) =>
            @signalr.Identity::user(@signalr.UserId::parse(token.expose()))
          None => @signalr.Identity::anonymous()
        }
      },
      authorize=identity => {
        !(identity.user_id() is Some(user) && user.to_string() == "eve")
      },
    )
    let server = @server.Server::bind(
      @server.BindAddress::parse("127.0.0.1:0"),
      options,
      running.service(),
    )
    let url = @client.HubUrl::parse("http://\{server.address()}/test")
    let token = (user : String) => {
      @client.ClientOptions::new(access_token=() => {
        Some(@signalr.AccessToken::parse(user))
      })
    }
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => server.run())
      let refused = @client.connect(url, connection => {
        connection.invoke(secret, ()) catch {
          @signalr.HubError(text) => text
          error => raise error
        }
      })
      assert_true(refused.contains("'secret'"))
      assert_true(refused.contains("not authorized"))
      assert_eq(calls.val, 0)
      assert_eq(
        @client.connect(url, options=token("ana"), connection => {
          connection.invoke(secret, ())
        }),
        "for ana",
      )
      let status = @client.connect(url, options=token("eve"), _ => "connected") catch {
        @client.ClientError::NegotiateFailed(text) => text
        error => raise error
      }
      assert_true(status.contains("403"))
      group.return_immediately()
    })
  })
}
