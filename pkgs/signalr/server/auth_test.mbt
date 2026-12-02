///|
/// Options of the hub `/calc` with an authenticator: the token `good-<user>`
/// gives that user, the token `broken` fails, and another token is refused with
/// a reason that holds the token. The user `eve` is not permitted.
fn auth_options(
  tokens : Array[String],
  events : Array[@server.ServerEvent],
) -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    authenticate=credentials => {
      guard credentials.token is Some(token) else {
        return @signalr.Identity::anonymous()
      }
      let text = token.expose()
      tokens.push(text)
      guard text != "broken" else { fail("no database for broken") }
      guard text.has_prefix("good-") else {
        raise @signalr.AuthRejected("unknown token \{text}")
      }
      @signalr.Identity::user(@signalr.UserId::parse(text[5:].to_owned()))
    },
    authorize=identity => {
      !(identity.user_id() is Some(user) && user.to_string() == "eve")
    },
    on_event=event => events.push(event),
  )
}

///|
/// The status of a negotiate request with an optional header and query.
async fn negotiate_status(
  address : String,
  bearer? : String,
  query~ : String = "",
) -> Int32 {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  if bearer is Some(token) {
    headers[@http.CaseInsensitiveString("Authorization")] = "Bearer \{token}"
  }
  let (response, _) = @http.request_text(
    Post,
    "http://\{address}/calc/negotiate?negotiateVersion=1\{query}",
    "",
    headers~,
  )
  response.code
}

///|
async test "the token comes from the header, and then from the query" {
  let tokens = []
  with_server(options=auth_options(tokens, []), (address, _) => {
    assert_eq(negotiate_status(address, query="&access_token=good-q"), 200)
    assert_eq(
      negotiate_status(address, bearer="good-h", query="&access_token=good-q"),
      200,
    )
    assert_eq(negotiate_status(address), 200)
    assert_eq(upgrade_status("ws://\{address}/calc?access_token=good-w"), 101)
  })
  assert_eq(tokens, ["good-q", "good-h", "good-w"])
}

///|
async test "a refused token gives 401, a refused identity 403, and a failure 500" {
  let events = []
  with_server(options=auth_options([], events), (address, _) => {
    assert_eq(negotiate_status(address, bearer="bad-secret"), 401)
    assert_eq(
      upgrade_status("ws://\{address}/calc?access_token=bad-secret"),
      401,
    )
    assert_eq(negotiate_status(address, bearer="good-eve"), 403)
    assert_eq(upgrade_status("ws://\{address}/calc?access_token=good-eve"), 403)
    assert_eq(negotiate_status(address, bearer="broken"), 500)
  })
  let text = events.map(event => @debug.to_string(event)).join("\n")
  assert_true(text.contains("unknown token [REDACTED]"))
  assert_true(text.contains("/calc?access_token=[REDACTED]"))
  for secret in ["bad-secret", "good-eve", "broken"] {
    assert_false(text.contains(secret))
  }
}

///|
async test "the identity of the negotiate request stays with the connection" {
  let users = []
  let seen : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let add = add_method()
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("calc")).server(
    add,
  )
  let service = @server.HubService::new(contract, invoke=(_, _) => None, connected=connection => {
    users.push(connection.identity().user_id().map(user => user.to_string()))
    seen.put(())
  })
  let events = []
  with_server(options=auth_options([], events), service~, (address, _) => {
    let headers : Map[@http.CaseInsensitiveString, String] = Map([])
    headers[@http.CaseInsensitiveString("Authorization")] = "Bearer good-ana"
    let (_, body) = @http.request_text(
      Post,
      "http://\{address}/calc/negotiate?negotiateVersion=1",
      "",
      headers~,
    )
    guard @signalr.NegotiateResponse::parse(body.text())
      is Connection(connection) else {
      fail("expected a connection")
    }
    for url in ["/calc?id=\{connection.transport_id()}", "/calc"] {
      let ws = @websocket.Conn::connect("ws://\{address}\{url}")
      ws.send_text(@signalr.HandshakeRequest::json().to_frame())
      ignore(next_text(ws))
      // The connect handler has the identity.
      seen.get()
      ws.close()
    }
    // No event holds the connection token.
    let text = events.map(event => @debug.to_string(event)).join("\n")
    assert_true(text.contains("/calc?id=[REDACTED]"))
    assert_false(text.contains(connection.transport_id()))
  })
  assert_eq(users, [Some("ana"), None])
}
