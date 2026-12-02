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
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[Socket] =
  #|(adapter, url, token, signal) => adapter.open(url, token, signal)

///|
extern "js" fn WebSocketAdapter::supports_headers(
  self : WebSocketAdapter,
) -> Int32 =
  #|(adapter) => adapter.supportsHeaders()

///|
extern "js" fn Socket::next(
  self : Socket,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[Int32] =
  #|(socket, signal) => socket.next(signal)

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
/// Each wait gives an abort signal to the adapter, because a wait for a promise
/// with no signal cannot be cancelled.
async fn open_transport(
  url : String,
  access_token : @signalr.AccessToken?,
) -> Transport {
  let token = match access_token {
    Some(token) => token.expose()
    None => ""
  }
  let socket = @js_async.run_promise(signal => adapter.open(url, token, signal))
  {
    send: text => socket.send(text),
    receive: () => {
      if @js_async.run_promise(signal => socket.next(signal)) == 1 {
        Some(socket.take())
      } else {
        None
      }
    },
    finish: () => socket.close(),
    close: () => socket.close(),
  }
}
