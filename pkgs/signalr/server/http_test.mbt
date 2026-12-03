///|
/// The error of a reply, or `None` when the reply is valid.
fn reply_error(
  status : Int32,
  headers~ : ArrayView[(String, String)] = [],
  body~ : Bytes = b"",
) -> @server.HttpReplyError? {
  try {
    ignore(@server.HttpReply::new(status, headers~, body~))
    None
  } catch {
    error => Some(error)
  }
}

///|
test "a reply checks its status, its headers and its body" {
  assert_true(reply_error(199) is Some(InvalidStatus(199)))
  assert_eq(reply_error(200), None)
  assert_eq(reply_error(599), None)
  assert_true(reply_error(600) is Some(InvalidStatus(600)))
  for status in [204, 205, 304] {
    assert_eq(reply_error(status), None)
    assert_true(
      reply_error(status, body=b"x") is Some(BodyNotAllowed(status=found)) &&
      found == status,
    )
  }
  assert_true(
    reply_error(200, headers=[("", "x")]) is Some(InvalidHeaderName("")),
  )
  assert_true(
    reply_error(200, headers=[("X Y", "x")]) is Some(InvalidHeaderName("X Y")),
  )
  assert_eq(reply_error(200, headers=[("X-Y", "a\tb ~")]), None)
  for value in ["a\r\nSet-Cookie: b", "a\u{7f}", "\u{e9}"] {
    assert_true(
      reply_error(200, headers=[("X-Y", value)])
      is Some(InvalidHeaderValue(name="X-Y")),
    )
  }
  assert_true(
    reply_error(200, headers=[("content-LENGTH", "3")])
    is Some(ReservedHeader("content-LENGTH")),
  )
  assert_true(
    reply_error(200, headers=[("X-Y", "1"), ("x-y", "2")])
    is Some(DuplicateHeader("x-y")),
  )
  let reply = @server.HttpReply::new(
    200,
    headers=[("Content-Type", "text/html")],
    body=b"<p>",
  )
  assert_eq(reply.status(), 200)
  assert_eq(reply.header("content-type"), Some("text/html"))
  assert_eq(reply.body(), b"<p>")
  assert_eq(@server.HttpReply::not_found().status(), 404)
}

///|
test "a request value needs no socket" {
  let request = @server.HttpRequest::new(Get, "/a%20b?x=1+2&x=3", headers=[
    ("Host", "127.0.0.1:5000"),
  ])
  assert_true(request.method_() is Get)
  assert_eq(request.path(), "/a%20b")
  assert_eq(request.query("x"), Some("1 2"))
  assert_eq(request.query("y"), None)
  assert_eq(request.header("host"), Some("127.0.0.1:5000"))
  assert_eq(request.header("Origin"), None)
}

///|
/// A page server: the page at `/`, a reply with no body at `/empty`, a failure at
/// `/broken` and 404 for other paths.
fn pages(request : @server.HttpRequest) -> @server.HttpReply raise {
  match request.path() {
    "/" =>
      @server.HttpReply::new(
        200,
        headers=[
          ("Content-Type", "text/html; charset=utf-8"),
          ("Cache-Control", "no-store"),
        ],
        body=b"<h1>calc</h1>",
      )
    "/empty" => @server.HttpReply::new(204)
    "/broken" => fail("no page for secret-token")
    _ => @server.HttpReply::not_found()
  }
}

///|
async test "one server gives a page and its hub" {
  let events : Array[@server.ServerEvent] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => pages(request),
    on_event=event => events.push(event),
  )
  with_server(options~, (address, _) => {
    let (response, body) = @http.request_text(Get, "http://\{address}/", "")
    assert_eq(response.code, 200)
    assert_eq(
      response.headers.get("Content-Type"),
      Some("text/html; charset=utf-8"),
    )
    assert_eq(response.headers.get("Cache-Control"), Some("no-store"))
    assert_eq(response.headers.get("Content-Length"), Some("13"))
    assert_eq(body.text(), "<h1>calc</h1>")
    let (missing, _) = @http.request_text(Get, "http://\{address}/no", "")
    assert_eq(missing.code, 404)
    // The fallback gets a POST, and the server skips its body.
    let (posted, _) = @http.request_text(Post, "http://\{address}/", "ignored")
    assert_eq(posted.code, 200)
    // The hub paths stay with the hub.
    let (wrong, _) = @http.request_text(
      Get,
      "http://\{address}/calc/negotiate",
      "",
    )
    assert_eq(wrong.code, 405)
    assert_eq(upgrade_status("ws://\{address}/calc"), 101)
  })
  assert_true(events.contains(Replied(method_="GET", target="/", status=200)))
}

///|
async test "replies with no body keep the connection usable" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => pages(request),
  )
  with_server(options~, (address, _) => {
    let tcp = @socket.Tcp::connect(@socket.Addr::parse(address))
    defer tcp.close()
    let request = (line : String) => {
      "\{line} HTTP/1.1\r\nHost: \{address}\r\n\r\n"
    }
    // One TCP connection carries the three requests.
    tcp.write(
      @utf8.encode(request("HEAD /") + request("GET /empty") + request("GET /")),
    )
    let mut text = ""
    while !text.contains("<h1>calc</h1>") {
      guard tcp.read() is Some(bytes) else { break }
      text += @utf8.decode(bytes)
    }
    let replies = text.split("HTTP/1.1 ").map(part => part.to_owned()).collect()
    assert_eq(replies.length(), 4)
    assert_true(replies[1].has_prefix("200 OK\r\n"))
    assert_true(replies[1].contains("Content-Length: 13\r\n"))
    assert_true(replies[1].has_suffix("\r\n\r\n"))
    assert_true(replies[2].has_prefix("204 No Content\r\n"))
    assert_false(replies[2].contains("Content-Length"))
    assert_true(replies[2].has_suffix("\r\n\r\n"))
    assert_true(replies[3].has_suffix("\r\n\r\n<h1>calc</h1>"))
  })
}

///|
async test "a failure of the fallback gives 500 and the log has no token" {
  let events : Array[@server.ServerEvent] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => pages(request),
    on_event=event => events.push(event),
  )
  with_server(options~, (address, _) => {
    let (response, body) = @http.request_text(
      Get,
      "http://\{address}/broken?access_token=secret-token",
      "",
    )
    assert_eq(response.code, 500)
    assert_eq(body.text(), "")
    let (after, _) = @http.request_text(Get, "http://\{address}/", "")
    assert_eq(after.code, 200)
  })
  guard events[0] is Refused(target~, reason~) else { fail("no reason") }
  assert_eq(target, "/broken?access_token=[REDACTED]")
  assert_true(reason.has_prefix("the fallback failed: "))
  assert_false(reason.contains("secret-token"))
}

///|
/// Admit a request with no origin or with the origin of `host`.
fn same_origin(request : @server.HttpRequest) -> @server.Admission {
  match (request.header("Host"), request.header("Origin")) {
    (_, None) => Admit
    (Some(host), Some(origin)) if origin == "http://\{host}" => Admit
    (_, Some(origin)) => Deny("the origin \{origin}")
  }
}

///|
async test "admit sees each request first" {
  let events : Array[@server.ServerEvent] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    admit=same_origin,
    fallback=request => pages(request),
    // The check runs before the authenticator.
    authenticate=_ => {
      events.push(AcceptFailed("authenticated"))
      @signalr.Identity::anonymous()
    },
    on_event=event => events.push(event),
  )
  with_server(options~, (address, _) => {
    let status = async fn(
      method_ : @http.RequestMethod,
      path : String,
      origin : String,
    ) -> Int32 {
      let headers : @http.Headers = Map([])
      headers["Origin"] = origin
      let (response, _) = @http.request_text(
        method_,
        "http://\{address}\{path}",
        "",
        headers~,
      )
      response.code
    }
    let evil = "http://evil.example"
    assert_eq(status(Get, "/", evil), 403)
    assert_eq(status(Post, "/calc/negotiate?negotiateVersion=1", evil), 403)
    assert_eq(status(Get, "/calc", evil), 403)
    assert_false(events.contains(AcceptFailed("authenticated")))
    assert_true(
      events.contains(Refused(target="/calc", reason="the origin \{evil}")),
    )
    let own = "http://\{address}"
    assert_eq(status(Get, "/", own), 200)
    assert_eq(status(Post, "/calc/negotiate?negotiateVersion=1", own), 200)
  })
}

///|
async test "a WebSocket from another origin gets 403" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    admit=same_origin,
  )
  with_server(options~, (address, _) => {
    let upgrade = async fn(origin : String) -> Int32 {
      try {
        let headers : @http.Headers = Map([])
        headers["Origin"] = origin
        let ws = @websocket.Conn::connect("ws://\{address}/calc", headers~)
        ws.close()
        101
      } catch {
        @websocket.WebSocketError::HandshakeRejected(_, response) =>
          response.code
        _ => 0
      }
    }
    assert_eq(upgrade("http://evil.example"), 403)
    assert_eq(upgrade("http://\{address}"), 101)
  })
}

///|
async test "a drain refuses a new page request" {
  let started : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let wait = @signalr.HubMethod::call(
    @signalr.MethodName::parse("wait"),
    @signalr.args0(),
    @signalr.unit(),
  )
  let service = @server.HubService::new(
    @signalr.HubContract::new(@signalr.HubName::parse("calc")).server(wait),
    invoke=(_, _) => {
      started.put(())
      release.get()
      None
    },
  )
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => pages(request),
  )
  with_server(options~, service~, (address, server) => {
    let ws = @websocket.Conn::connect("ws://\{address}/calc")
    ws.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(ws), "{}\u{1E}")
    ws.send_text(
      "{\"type\":1,\"invocationId\":\"1\",\"target\":\"wait\",\"arguments\":[]}\u{1E}",
    )
    started.get()
    @async.with_task_group(group => {
      group.spawn_bg(() => ignore(server.stop()))
      let (response, _) = @http.request_text(Get, "http://\{address}/", "")
      assert_eq(response.code, 503)
      release.put(())
    })
  })
}
