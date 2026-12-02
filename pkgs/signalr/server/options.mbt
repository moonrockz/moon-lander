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
}

///|
/// The options of a server for the hub at `endpoint`. Detailed errors are off
/// unless the program turns them on.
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
  }
}

///|
/// The hub endpoint path.
pub fn ServerOptions::endpoint(self : ServerOptions) -> @signalr.EndpointPath {
  self.endpoint
}
