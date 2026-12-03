///|
async test "a repeated header is the same in a request value and from a client" {
  let seen : Array[String?] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    admit=request => {
      seen.push(request.header("origin"))
      Deny("no")
    },
  )
  with_server(options~, (address, _) => {
    let tcp = @socket.Tcp::connect(@socket.Addr::parse(address))
    defer tcp.close()
    tcp.write(
      @utf8.encode(
        "GET / HTTP/1.1\r\nHost: a\r\nOrigin: http://b\r\nOrigin: http://a\r\n\r\n",
      ),
    )
    ignore(tcp.read())
  })
  let value = @server.HttpRequest::new(Get, "/", headers=[
    ("Origin", "http://b"),
    ("origin", "http://a"),
  ])
  assert_eq(value.header("Origin"), Some("http://b,http://a"))
  assert_eq(seen, [value.header("Origin")])
}

///|
async test "hub calls succeed on a server with a fallback" {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => pages(request),
  )
  with_server(options~, (address, _) => {
    let ws = @websocket.Conn::connect("ws://\{address}/calc")
    ws.send_text(@signalr.HandshakeRequest::json().to_frame())
    assert_eq(next_text(ws), "{}\u{1E}")
    ws.send_text(
      "{\"type\":1,\"invocationId\":\"1\",\"target\":\"add\",\"arguments\":[2,3]}\u{1E}",
    )
    assert_eq(
      next_text(ws),
      "{\"type\":3,\"invocationId\":\"1\",\"result\":5}\u{1E}",
    )
    ws.close()
  })
}

///|
async test "the reason of a denial holds no secret and does not go to the client" {
  let events : Array[@server.ServerEvent] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    admit=request => {
      let query = name => request.query(name).unwrap_or("")
      let bearer = request.header("Authorization").unwrap_or("")
      Deny(
        "\{bearer}, \{query("access_token")}, \{query("id")}, \{query("page")}",
      )
    },
    on_event=event => events.push(event),
  )
  with_server(options~, (address, _) => {
    let headers : @http.Headers = Map([])
    headers["Authorization"] = "Bearer first-secret"
    let (response, body) = @http.request_text(
      Get,
      "http://\{address}/?access_token=first-secret-2&id=third%2Dsecret&page=7",
      "",
      headers~,
    )
    assert_eq(response.code, 403)
    assert_eq(body.text(), "")
  })
  guard events[0] is Refused(reason~, ..) else { fail("no reason") }
  assert_eq(reason, "Bearer [REDACTED], [REDACTED], [REDACTED], 7")
}

///|
async test "a CONNECT request does not reach the fallback" {
  let calls : Array[String] = []
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=request => {
      calls.push(request.path())
      pages(request)
    },
  )
  with_server(options~, (address, _) => {
    let tcp = @socket.Tcp::connect(@socket.Addr::parse(address))
    defer tcp.close()
    tcp.write(
      @utf8.encode("CONNECT other:443 HTTP/1.1\r\nHost: other:443\r\n\r\n"),
    )
    guard tcp.read() is Some(bytes) else { fail("no reply") }
    assert_true(@utf8.decode(bytes).has_prefix("HTTP/1.1 405 "))
  })
  assert_eq(calls, [])
}

///|
/// More than the buffers of a socket hold. It is made before the tests, because the
/// tests share one event loop, and some of them measure short times.
let large : Bytes = Bytes::make(64 * 1024 * 1024, b'x')

///|
/// Run a server with place for one connection. The first client sends `text` and
/// then does nothing, and the next client must still get its page.
async fn next_client_after(text : String) -> Unit {
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    max_connections=@signalr.CountLimit::of(1),
    handshake_timeout=@signalr.TimeLimit::milliseconds(300),
    admit=request => {
      if request.path() == "/denied" {
        Deny("no")
      } else {
        Admit
      }
    },
    fallback=request => {
      if request.path() == "/large" {
        @server.HttpReply::new(200, body=large)
      } else {
        pages(request)
      }
    },
  )
  with_server(options~, (address, _) => {
    let idle = @socket.Tcp::connect(@socket.Addr::parse(address))
    defer idle.close()
    idle.write(@utf8.encode(text))
    let code = @async.with_timeout(20000, () => {
      let (response, _) = @http.request_text(Get, "http://\{address}/", "")
      response.code
    })
    assert_eq(code, 200)
  })
}

///|
async test "a client that does not read a large page loses its connection" {
  next_client_after("GET /large HTTP/1.1\r\nHost: a\r\n\r\n")
}

///|
async test "a client that does not send its request body loses its connection" {
  for path in ["/", "/denied", "/calc/negotiate"] {
    next_client_after(
      "POST \{path} HTTP/1.1\r\nHost: a\r\nContent-Length: 1000000\r\n\r\n",
    )
  }
}

///|
async test "a client that reads a large page gets all of it" {
  // Not a multiple of the part size of the server.
  let body = Bytes::makei(200001, i => (i % 127 + 1).to_byte())
  let options = @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/calc"),
    fallback=_ => @server.HttpReply::new(200, body~),
  )
  with_server(options~, (address, _) => {
    let (response, found) = @http.request_text(Get, "http://\{address}/", "")
    assert_eq(response.code, 200)
    assert_true(@utf8.encode(found.text()) == body)
  })
}
