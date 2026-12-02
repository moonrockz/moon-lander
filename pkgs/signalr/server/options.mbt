///|
/// The options of a hub server. Each time limit is a parsed value; the defaults
/// are the defaults of ASP.NET Core SignalR.
pub struct ServerOptions {
  priv endpoint : @signalr.EndpointPath
  priv keep_alive : @signalr.TimeLimit
  priv client_timeout : @signalr.TimeLimit
  priv handshake_timeout : @signalr.TimeLimit
  priv negotiate_timeout : @signalr.TimeLimit
  priv max_message_size : @signalr.SizeLimit
  priv outgoing_messages : @signalr.CountLimit
  priv parallel_calls : @signalr.CountLimit
  priv detailed_errors : Bool
  priv authenticate : (async (@signalr.Credentials) -> @signalr.Identity)?
  priv authorize : (@signalr.Identity) -> Bool
  priv on_event : (ServerEvent) -> Unit
}

///|
/// An event of a server for a log. Its texts hold no access token and no
/// connection token.
#derive(Eq, Debug)
pub(all) enum ServerEvent {
  /// The server replied to a request. `target` is the redacted request target.
  Replied(method_~ : String, target~ : String, status~ : Int32)
  /// The authenticator refused a request, with its reason.
  Refused(target~ : String, reason~ : String)
}

///|
pub extend ServerEvent with Eq::{equal, not_equal}

///|
pub extend ServerEvent with @debug.Debug::{to_repr}

///|
/// The options of a server for the hub at `endpoint`. Detailed errors are off
/// unless the program turns them on.
///
/// `authenticate` gives the identity of each new connection, or raises
/// `AuthRejected`, which gives the status 401. With no authenticator, each
/// connection is anonymous. `authorize` is the policy for every connection; a
/// refusal gives the status 403. `on_event` gets the events for a log.
pub fn ServerOptions::new(
  endpoint : @signalr.EndpointPath,
  keep_alive~ : @signalr.TimeLimit = @signalr.TimeLimit::default_keep_alive(),
  client_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_client_timeout(),
  handshake_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_handshake_timeout(),
  negotiate_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_handshake_timeout(),
  max_message_size~ : @signalr.SizeLimit = @signalr.SizeLimit::default_message_size(),
  outgoing_messages~ : @signalr.CountLimit = @signalr.CountLimit::default_outgoing_messages(),
  parallel_calls~ : @signalr.CountLimit = @signalr.CountLimit::default_parallel_calls(),
  detailed_errors~ : Bool = false,
  authenticate? : async (@signalr.Credentials) -> @signalr.Identity,
  authorize~ : (@signalr.Identity) -> Bool = _ => true,
  on_event~ : (ServerEvent) -> Unit = _ => (),
) -> ServerOptions {
  {
    endpoint,
    keep_alive,
    client_timeout,
    handshake_timeout,
    negotiate_timeout,
    max_message_size,
    outgoing_messages,
    parallel_calls,
    detailed_errors,
    authenticate,
    authorize,
    on_event,
  }
}

///|
/// The hub endpoint path.
pub fn ServerOptions::endpoint(self : ServerOptions) -> @signalr.EndpointPath {
  self.endpoint
}

///|
/// The options with one more listener for the server events. It gets each event
/// after the listeners that the options have.
pub fn ServerOptions::with_listener(
  self : ServerOptions,
  listener : (ServerEvent) -> Unit,
) -> ServerOptions {
  let first = self.on_event
  {
    ..self,
    on_event: event => {
      first(event)
      listener(event)
    },
  }
}
