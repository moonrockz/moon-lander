///|
/// A browser cannot set headers on a WebSocket, so there the access token goes
/// into the `access_token` query value. The WebSocket of Node.js and Bun takes
/// headers, so there the token goes into the `Authorization` header (design
/// CLI-1).
fn token_in_query() -> Bool {
  adapter.supports_headers() == 0
}

///|
#external
priv type WebSocketAdapter

///|
#external
priv type Socket

///|
extern "js" fn WebSocketAdapter::open(
  self : WebSocketAdapter,
  url : String,
  token : String,
) -> @js_async.Promise[Socket] =
  #|(adapter, url, token) => adapter.open(url, token)

///|
extern "js" fn WebSocketAdapter::supports_headers(
  self : WebSocketAdapter,
) -> Int32 =
  #|(adapter) => adapter.supportsHeaders()

///|
extern "js" fn Socket::next(self : Socket) -> @js_async.Promise[Int32] =
  #|(socket) => socket.next()

///|
extern "js" fn Socket::take(self : Socket) -> String =
  #|(socket) => socket.take()

///|
extern "js" fn Socket::send(self : Socket, text : String) -> Unit =
  #|(socket, text) => socket.send(text)

///|
extern "js" fn Socket::close(self : Socket) -> Unit =
  #|(socket) => socket.close()

///|
let adapter : WebSocketAdapter = websocket_adapter()

///|
async fn open_transport(url : String, access_token : String?) -> Transport {
  let socket = adapter.open(url, access_token.unwrap_or("")).wait()
  {
    send: text => socket.send(text),
    receive: () => {
      if socket.next().wait() == 1 {
        Some(socket.take())
      } else {
        None
      }
    },
    close: () => socket.close(),
  }
}
