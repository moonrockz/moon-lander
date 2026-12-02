///|
pub fn production_options() -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/chat"),
    max_connections=@signalr.CountLimit::of(5000),
    max_message_size=@signalr.SizeLimit::bytes(65536),
    outgoing_messages=@signalr.CountLimit::of(256),
  )
}

///|
/// A logger that writes each event to the standard output.
priv struct PrintLogger {}

///|
impl @logging.Logger for PrintLogger with fn log(_, event) {
  println(event.to_line())
}

///|
/// Add the chat hub to a host with a logger and 20 seconds for the open calls.
pub fn add_chat(
  builder : @hosting.HostBuilder[Unit],
  scope : @hubs_hosting.HubScope,
  hub : @hubs.Hub,
) -> @hosting.HostBuilder[Unit] raise {
  builder
  |> @hosting.shutdown_timeout(@lander_core.TimeLimit::seconds(30))
  |> @hubs_hosting.hub_service(
    scope,
    "chat-hub",
    @server.BindAddress::parse("127.0.0.1:5080"),
    production_options(),
    hub,
    drain_limit=@signalr.TimeLimit::seconds(20),
    logger=PrintLogger::{ },
  )
}
