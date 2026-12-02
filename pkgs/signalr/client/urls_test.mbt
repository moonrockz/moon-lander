///|
test "negotiate and WebSocket URLs of a hub" {
  let token = @signalr.AccessToken::parse("a.b+c")
  let plain = @client.HubUrl::parse("http://127.0.0.1:5000/chat")
  assert_eq(
    plain.negotiate(),
    "http://127.0.0.1:5000/chat/negotiate?negotiateVersion=1",
  )
  assert_eq(plain.websocket(), "ws://127.0.0.1:5000/chat")
  assert_eq(
    plain.websocket(id="t+1/=é"),
    "ws://127.0.0.1:5000/chat?id=t%2B1%2F%3D%C3%A9",
  )
  let query = @client.HubUrl::parse("https://host/chat/?tenant=a")
  assert_eq(
    query.negotiate(),
    "https://host/chat/negotiate?negotiateVersion=1&tenant=a",
  )
  assert_eq(
    query.websocket(id="x", access_token=token),
    "wss://host/chat?tenant=a&id=x&access_token=a.b%2Bc",
  )
  assert_eq(query.to_string(), "https://host/chat?tenant=a")
}

///|
test "a hub URL has an HTTP scheme and a host, and no fragment or space" {
  let cases : Array[(String, @client.HubUrlRule)] = [
    ("", NotHttp),
    ("127.0.0.1:5000/chat", NotHttp),
    ("ws://host/chat", NotHttp),
    ("http://", NoHost),
    ("http:///chat", NoHost),
    ("https://:5000/chat", NoHost),
    ("http://host/chat#top", Fragment),
    ("http://host/a b", CharNotAllowed(' ')),
    ("http://host/a\nb", CharNotAllowed('\n')),
  ]
  for case in cases {
    let found = try {
      ignore(@client.HubUrl::parse(case.0))
      None
    } catch {
      InvalidHubUrl(text~, rule~) => {
        assert_eq(text, case.0)
        Some(rule)
      }
    }
    assert_eq(found, Some(case.1))
  }
}
