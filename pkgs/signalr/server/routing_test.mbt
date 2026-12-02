///|
test "routes of the hub endpoint" {
  let endpoint = @signalr.EndpointPath::parse("/chat")
  assert_eq(
    @server.route(endpoint, Post, "/chat/negotiate?negotiateVersion=1"),
    Negotiate(Version1),
  )
  assert_eq(
    @server.route(endpoint, Post, "/chat/negotiate?negotiateVersion=2"),
    Negotiate(Version1),
  )
  assert_eq(
    @server.route(endpoint, Post, "/chat/negotiate"),
    Negotiate(Version0),
  )
  assert_eq(
    @server.route(endpoint, Post, "/chat/negotiate?negotiateVersion=x"),
    Negotiate(Version0),
  )
  for text in ["0", "00", "", "-1", "1x"] {
    assert_eq(
      @server.route(endpoint, Post, "/chat/negotiate?negotiateVersion=\{text}"),
      Negotiate(Version0),
    )
  }
  assert_eq(
    @server.route(
      endpoint,
      Post,
      "/chat/negotiate?negotiateVersion=99999999999999999999",
    ),
    Negotiate(Version1),
  )
  assert_eq(@server.route(endpoint, Get, "/chat/negotiate"), MethodNotAllowed)
  assert_eq(@server.route(endpoint, Post, "/news/negotiate"), NotFound)
  assert_eq(@server.route(endpoint, Get, "/chat?id=abc"), Connect(Some("abc")))
  assert_eq(@server.route(endpoint, Get, "/chat"), Connect(None))
  assert_eq(@server.route(endpoint, Get, "/chatty"), NotFound)
  let (path, query) = @server.split_target(
    "/chat?id=a%2Bb&access_token=x+y&id=second",
  )
  assert_eq(path, "/chat")
  assert_eq(query.get("id"), Some("a+b"))
  assert_eq(query.get("access_token"), Some("x y"))
}

///|
test "negotiated connections are found by token, or by connection ID for version 0" {
  let timeout = @signalr.TimeLimit::seconds(15)
  let nobody = @signalr.Identity::anonymous()
  let ana = @signalr.Identity::user(@signalr.UserId::parse("ana"))
  let v1 : @signalr.NegotiatedConnection = {
    connection_id: @signalr.ConnectionId::parse("c1"),
    token: Version1(@signalr.ConnectionToken::parse("t1")),
    transports: ReadOnlyArray::from_array([]),
  }
  let v0 : @signalr.NegotiatedConnection = {
    connection_id: @signalr.ConnectionId::parse("c0"),
    token: Version0,
    transports: ReadOnlyArray::from_array([]),
  }
  let registry = @server.Negotiations::new(timeout)
    .add(v1, ana, 0L)
    .add(v0, nobody, 0L)
  // A version 1 connection accepts only its token.
  let (_, by_id) = registry.attach("c1", 1L)
  assert_eq(by_id, NotFound)
  let (registry, found) = registry.attach("t1", 1L)
  assert_eq(found, Found(v1, ana))
  let (_, again) = registry.attach("t1", 2L)
  assert_eq(again, InUse)
  let (registry, zero) = registry.attach("c0", 1L)
  assert_eq(zero, Found(v0, nobody))
  assert_eq(registry.remove("t1").length(), 1)
}

///|
test "a negotiated connection expires after the negotiate timeout" {
  let nobody = @signalr.Identity::anonymous()
  let connection : @signalr.NegotiatedConnection = {
    connection_id: @signalr.ConnectionId::parse("c1"),
    token: Version1(@signalr.ConnectionToken::parse("t1")),
    transports: ReadOnlyArray::from_array([]),
  }
  let registry = @server.Negotiations::new(@signalr.TimeLimit::seconds(15)).add(
    connection, nobody, 1000L,
  )
  let (_, before) = registry.attach("t1", 15999L)
  assert_eq(before, Found(connection, nobody))
  let (after_registry, after) = registry.attach("t1", 16000L)
  assert_eq(after, NotFound)
  assert_eq(after_registry.length(), 0)
  assert_eq(registry.expire(16000L).length(), 0)
  assert_eq(registry.expire(15999L).length(), 1)
}
