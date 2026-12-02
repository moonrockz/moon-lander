///|
/// A text transport of one connection.
priv struct Transport {
  send : async (String) -> Unit
  /// The next text message, or `None` when the transport closed.
  receive : async () -> String?
  close : async () -> Unit
}
