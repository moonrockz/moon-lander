///|
priv enum UploadEvent {
  /// An item, and the function that lets the session read more messages.
  Item(@signalr.HubValue, () -> Unit)
  Ended(String?)
}

///|
/// The end of a call to the client.
priv enum ClientReply {
  Done(@signalr.Outcome)
  /// The connection ended first.
  Lost
}

///|
priv enum SessionEvent {
  Text(String)
  /// The connect handler completed, with an error text when it refused the
  /// connection.
  Connected(String?)
  Finished(Int32, @signalr.Outcome)
  Item(@signalr.InvocationId, @signalr.HubValue)
  Outgoing(@signalr.MethodName, Array[@signalr.HubValue])
  ClientCall(
    @signalr.MethodName,
    Array[@signalr.HubValue],
    @aqueue.Queue[ClientReply],
  )
  CloseRequested(String?, Bool)
  Tick
  TransportEnded(String)
  Drain
}

///|
/// Put `value` into `queue` with no wait. A closed queue drops it.
fn[X] put_now(queue : @aqueue.Queue[X], value : X) -> Unit {
  ignore(queue.try_put(value) catch { _ => false })
}

///|
/// The connection ended before the client gave a result.
#derive(Eq, Debug)
pub(all) suberror ConnectionLost {
  ConnectionLost(@signalr.ConnectionId)
}

///|
pub extend ConnectionLost with Eq::{equal, not_equal}

///|
pub extend ConnectionLost with @debug.Debug::{to_repr}

///|
/// One connection of a hub server, as the hub handlers see it.
pub struct Connection {
  priv id : @signalr.ConnectionId
  priv identity : @signalr.Identity
  priv events : @aqueue.Queue[SessionEvent]
  priv uploads : Map[@signalr.StreamId, @aqueue.Queue[UploadEvent]]
  /// The calls to the client that wait for the WebSocket, or for a result.
  priv outgoing : Ref[Int32]
  priv outgoing_limit : Int32
  /// Ends the connection at once, also when the client reads nothing.
  priv abort : Ref[(@signalr.DisconnectCause) -> Unit]
  /// The connect handler accepted the connection.
  priv accepted : Ref[Bool]
  /// The end of the drain time, when the server stops.
  priv drain_at : Ref[Int64?]
  /// Gets one value at the end of the session.
  priv done : @aqueue.Queue[SessionEnd]
}

///|
fn Connection::new(
  id : @signalr.ConnectionId,
  identity : @signalr.Identity,
  outgoing : @signalr.CountLimit,
) -> Connection {
  {
    id,
    identity,
    events: @aqueue.Queue(kind=Unbounded),
    uploads: Map([]),
    outgoing: Ref(0),
    outgoing_limit: outgoing.to_int(),
    abort: Ref(_ => ()),
    accepted: Ref(false),
    drain_at: Ref(None),
    done: @aqueue.Queue(kind=Unbounded),
  }
}

///|
/// The connection ID.
pub fn Connection::connection_id(self : Connection) -> @signalr.ConnectionId {
  self.id
}

///|
/// Who the connection belongs to.
pub fn Connection::identity(self : Connection) -> @signalr.Identity {
  self.identity
}

///|
/// Take a place in the queue of calls to the client. When the queue is full,
/// end this connection, so a client that does not read never slows the others.
fn Connection::take_place(self : Connection) -> Bool {
  if self.outgoing.val >= self.outgoing_limit {
    (self.abort.val)(SlowClient)
    return false
  }
  self.outgoing.val += 1
  true
}

///|
/// Call the client method `target` with `arguments` on this connection, with
/// no reply and no wait. Calls reach the client in the order of the sends. When
/// the queue of outgoing messages is full, the connection ends with the cause
/// `SlowClient`. A send to an ended connection has no effect.
pub fn Connection::send(
  self : Connection,
  target : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
) -> Unit {
  if self.take_place() {
    put_now(self.events, Outgoing(target, arguments))
  }
}

///|
/// Call the client method `target` with `arguments` on this connection, and
/// wait for its Completion. When the connection ends first, raise
/// `ConnectionLost`. A call holds its place in the queue of outgoing messages
/// until the client replies, also when the caller stops waiting.
pub async fn Connection::invoke(
  self : Connection,
  target : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
) -> @signalr.Outcome {
  let reply : @aqueue.Queue[ClientReply] = @aqueue.Queue(kind=Unbounded)
  guard self.take_place() &&
    (self.events.try_put(ClientCall(target, arguments, reply)) catch {
      _ => false
    }) else {
    raise ConnectionLost(self.id)
  }
  match reply.get() {
    Done(outcome) => outcome
    Lost => raise ConnectionLost(self.id)
  }
}

///|
/// End the event queue. A call to the client that the session did not handle gets
/// `Lost`, and a later call is refused, so no caller waits for a client that is gone.
fn Connection::end_events(self : Connection) -> Unit {
  while (self.events.try_get() catch { _ => None }) is Some(event) {
    if event is ClientCall(_, _, reply) {
      put_now(reply, Lost)
    }
  }
  self.events.close(clear=true)
}

///|
/// Close the connection with a Close message, with `error` when the reason is
/// an error. `allow_reconnect` asks the client to connect again.
pub fn Connection::close(
  self : Connection,
  error? : String,
  allow_reconnect~ : Bool = false,
) -> Unit {
  put_now(self.events, CloseRequested(error, allow_reconnect))
}

///|
/// The next item of the upload stream `stream_id` of the current call, or
/// `None` at the end of the stream. A stream that the client ends with an error
/// raises `HubError` with that text.
pub async fn Connection::read_upload(
  self : Connection,
  stream_id : @signalr.StreamId,
) -> @signalr.HubValue? {
  guard self.uploads.get(stream_id) is Some(queue) else { return None }
  match queue.get() {
    Item(value, release) => {
      release()
      Some(value)
    }
    Ended(error) => {
      self.uploads.remove(stream_id)
      match error {
        None => None
        Some(text) => raise @signalr.HubError(text)
      }
    }
  }
}

///|
/// The handlers of a hub server. `invoke` runs a call with one result and
/// gives the result, or `None` for a method with no result. `stream` runs a
/// streaming call and sends each item through its third argument. A handler
/// that raises `HubError` sends its text to the caller; another error sends a
/// generic text unless detailed errors are on.
pub struct HubService {
  priv contract : @signalr.HubContract
  priv invoke : async (Connection, @signalr.Call) -> @signalr.HubValue?
  priv stream : async (
    Connection,
    @signalr.Call,
    async (@signalr.HubValue) -> Unit,
  ) -> Unit
  priv connected : async (Connection) -> Unit
  priv disconnected : async (Connection, @signalr.DisconnectCause) -> Unit
}

///|
/// A hub service for `contract`.
pub fn HubService::new(
  contract : @signalr.HubContract,
  invoke~ : async (Connection, @signalr.Call) -> @signalr.HubValue?,
  stream? : async (Connection, @signalr.Call, async (@signalr.HubValue) -> Unit) -> Unit,
  connected? : async (Connection) -> Unit,
  disconnected? : async (Connection, @signalr.DisconnectCause) -> Unit,
) -> HubService {
  {
    contract,
    invoke,
    stream: stream.unwrap_or((_, call, _) => {
      raise @signalr.HubError("The method '\{call.target}' is not a stream.")
    }),
    connected: connected.unwrap_or(_ => ()),
    disconnected: disconnected.unwrap_or((_, _) => ()),
  }
}

///|
/// The contract of the service.
pub fn HubService::contract(self : HubService) -> @signalr.HubContract {
  self.contract
}

///|
/// The Completion error text for a handler error (design SRV-4).
pub fn error_text(
  error : Error,
  target : @signalr.MethodName,
  detailed : Bool,
) -> String {
  match error {
    @signalr.HubError(text) => text
    _ => {
      let generic = "An unexpected error occurred invoking '\{target}' on the server."
      if detailed {
        "\{generic} \{error}"
      } else {
        generic
      }
    }
  }
}
