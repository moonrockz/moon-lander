///|
/// A native WebSocket sends the access token in the `Authorization` header.
fn token_in_query() -> Bool {
  false
}

///|
async fn open_transport(
  url : String,
  access_token : @signalr.AccessToken?,
) -> Transport {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  if access_token is Some(token) {
    headers[@http.CaseInsensitiveString("Authorization")] = "Bearer \{token.expose()}"
  }
  let ws = @websocket.Conn::connect(url, headers~) catch {
    @websocket.WebSocketError::HandshakeRejected(_, response) =>
      raise TransportFailed(
        "the server replied HTTP \{response.code} \{response.reason}",
      )
    error => raise error
  }
  let closed = Ref(false)
  {
    send: text => ws.send_text(text),
    receive: () => {
      try {
        let message = ws.recv()
        Some(@utf8.decode(message.read_all()))
      } catch {
        @websocket.WebSocketError::ConnectionClosed(_) => None
        error => raise error
      }
    },
    finish: () => ws.send_close(),
    close: () => {
      if !closed.val {
        closed.val = true
        ws.close()
      }
    },
  }
}
