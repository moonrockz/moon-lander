///|
/// Why a connection ended.
#derive(Eq, Debug)
pub(all) enum DisconnectCause {
  /// The client sent a Close message, with its error text when it has one.
  ClientClosed(String?)
  /// The client sent nothing for the client timeout.
  TimedOut
  /// The client sent no complete handshake in the handshake timeout.
  HandshakeTimedOut
  /// The transport failed or the client ended it.
  TransportError(String)
  /// The client broke the protocol; the text names the fault.
  ProtocolViolation(String)
  /// The program closed the connection.
  ClosedByServer
  /// The server stopped with a drain.
  ServerStopped
}

///|
pub extend DisconnectCause with Eq::{equal, not_equal}

///|
pub extend DisconnectCause with @debug.Debug::{to_repr}

///|
priv enum UploadEvent {
  Item(@signalr.HubValue)
  Ended(String?)
}

///|
priv enum SessionEvent {
  Text(String)
  Finished(@signalr.InvocationId, @signalr.Outcome)
  Item(@signalr.InvocationId, @signalr.HubValue)
  Outgoing(@signalr.MethodName, Array[@signalr.HubValue])
  CloseRequested(String?, Bool)
  Tick
  TransportEnded(String)
  Drain(Int64)
}

///|
/// One connection of a hub server, as the hub handlers see it.
pub struct Connection {
  priv id : @signalr.ConnectionId
  priv events : @aqueue.Queue[SessionEvent]
  priv uploads : Map[@signalr.StreamId, @aqueue.Queue[UploadEvent]]
}

///|
/// The connection ID.
pub fn Connection::connection_id(self : Connection) -> @signalr.ConnectionId {
  self.id
}

///|
/// Call the client method `target` with `arguments` on this connection, with
/// no reply. The message goes out after the messages that are already queued.
pub async fn Connection::send(
  self : Connection,
  target : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
) -> Unit {
  self.events.put(Outgoing(target, arguments)) catch {
    _ => ()
  }
}

///|
/// Close the connection with a Close message, with `error` when the reason is
/// an error. `allow_reconnect` asks the client to connect again.
pub async fn Connection::close(
  self : Connection,
  error? : String,
  allow_reconnect~ : Bool = false,
) -> Unit {
  self.events.put(CloseRequested(error, allow_reconnect)) catch {
    _ => ()
  }
}

///|
/// The next item of the upload stream `stream_id` of the current call, or
/// `None` at the end of the stream. A stream that the client ends with an error
/// raises `HubError` with that text.
pub async fn Connection::read_upload(
  self : Connection,
  stream_id : @signalr.StreamId,
) -> @signalr.HubValue? raise @signalr.HubError {
  guard self.uploads.get(stream_id) is Some(queue) else { return None }
  let event = queue.get() catch { _ => return None }
  match event {
    Item(value) => Some(value)
    Ended(None) => None
    Ended(Some(error)) => raise HubError(error)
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
  priv disconnected : async (Connection, DisconnectCause) -> Unit
}

///|
/// A hub service for `contract`.
pub fn HubService::new(
  contract : @signalr.HubContract,
  invoke~ : async (Connection, @signalr.Call) -> @signalr.HubValue?,
  stream? : async (Connection, @signalr.Call, async (@signalr.HubValue) -> Unit) -> Unit,
  connected? : async (Connection) -> Unit,
  disconnected? : async (Connection, DisconnectCause) -> Unit,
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
