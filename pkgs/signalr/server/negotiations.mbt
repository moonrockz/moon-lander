///|
/// The result of a lookup of the `id` query value of a transport request.
#derive(Eq, Debug)
pub(all) enum Lookup {
  /// A negotiated connection that has no WebSocket yet.
  Found(@signalr.NegotiatedConnection, @signalr.Identity)
  /// No negotiated connection has this ID, or its negotiate timeout ended.
  NotFound
  /// The connection already has a WebSocket.
  InUse
}

///|
pub extend Lookup with Eq::{equal, not_equal}

///|
pub extend Lookup with @debug.Debug::{to_repr}

///|
priv struct Pending {
  connection : @signalr.NegotiatedConnection
  identity : @signalr.Identity
  expires_at : Int64
  attached : Bool
}

///|
/// The negotiated connections of a server. A version 1 connection is found by
/// its token; a version 0 connection by its connection ID. The value is
/// immutable and takes the time as an input, so tests need no real clock.
pub struct Negotiations {
  priv timeout : @signalr.TimeLimit
  priv pending : @hashmap.HashMap[String, Pending]
}

///|
/// No connections. A connection that gets no WebSocket within `timeout` is
/// removed.
pub fn Negotiations::new(timeout : @signalr.TimeLimit) -> Negotiations {
  { timeout, pending: @hashmap.HashMap::empty(), }
}

///|
/// Add a connection of `identity` that was negotiated at `now`.
pub fn Negotiations::add(
  self : Negotiations,
  connection : @signalr.NegotiatedConnection,
  identity : @signalr.Identity,
  now : Int64,
) -> Negotiations {
  let pending = {
    connection,
    identity,
    expires_at: now + self.timeout.to_milliseconds(),
    attached: false,
  }
  { ..self, pending: self.pending.insert(connection.transport_id(), pending), }
}

///|
/// Look up `id` at `now`, and mark a found connection as attached.
pub fn Negotiations::attach(
  self : Negotiations,
  id : String,
  now : Int64,
) -> (Negotiations, Lookup) {
  guard self.pending.get(id) is Some(entry) else { return (self, NotFound) }
  if entry.attached {
    return (self, InUse)
  }
  if now >= entry.expires_at {
    return ({ ..self, pending: self.pending.remove(id), }, NotFound)
  }
  (
    { ..self, pending: self.pending.insert(id, { ..entry, attached: true, }), },
    Found(entry.connection, entry.identity),
  )
}

///|
/// Remove the connection with the transport ID `id`, when its WebSocket ends.
pub fn Negotiations::remove(self : Negotiations, id : String) -> Negotiations {
  { ..self, pending: self.pending.remove(id), }
}

///|
/// Remove the connections that have no WebSocket and whose timeout ended at
/// `now`.
pub fn Negotiations::expire(self : Negotiations, now : Int64) -> Negotiations {
  {
    ..self,
    pending: self.pending.filter((_, entry) => {
      entry.attached || now < entry.expires_at
    }),
  }
}

///|
/// The number of connections.
pub fn Negotiations::length(self : Negotiations) -> Int32 {
  self.pending.length()
}
