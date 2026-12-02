///|
/// A text transport of one connection. Each operation that waits can be cancelled.
priv struct Transport {
  send : async (String) -> Unit
  /// The next text message, or `None` when the transport closed.
  receive : async () -> String?
  /// End the WebSocket in the normal way, after the last message.
  finish : async () -> Unit
  /// End the WebSocket at once. A second call has no effect.
  close : () -> Unit
}
