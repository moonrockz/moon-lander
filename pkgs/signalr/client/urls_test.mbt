///|
test "negotiate and WebSocket URLs" {
  assert_eq(
    @client.negotiate_url("http://127.0.0.1:5000/chat"),
    "http://127.0.0.1:5000/chat/negotiate?negotiateVersion=1",
  )
  assert_eq(
    @client.negotiate_url("https://host/chat/?tenant=a"),
    "https://host/chat/negotiate?negotiateVersion=1&tenant=a",
  )
  assert_eq(
    @client.websocket_url("http://127.0.0.1:5000/chat", id="t+1/="),
    "ws://127.0.0.1:5000/chat?id=t%2B1%2F%3D",
  )
  assert_eq(
    @client.websocket_url(
      "https://host/chat?tenant=a",
      id="x",
      access_token="a.b c",
    ),
    "wss://host/chat?tenant=a&id=x&access_token=a.b%20c",
  )
  assert_eq(@client.websocket_url("http://h/chat"), "ws://h/chat")
}
