///|
/// The contract of the quickstart of the SignalR guides in `docs/guides/signalr`.
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => abort("not a method name: \{text}")
  }
}

///|
/// Clients call this method: `sendMessage(user, text)`.
pub let send_message : @signalr.HubMethod[(String, String), Unit] = @signalr.HubMethod::call(
  name("sendMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
  @signalr.unit(),
)

///|
/// The hub calls this method on clients: `receiveMessage(user, text)`.
pub let receive_message : @signalr.ClientMethod[(String, String)] = @signalr.ClientMethod::new(
  name("receiveMessage"),
  @signalr.args2(@signalr.string(), @signalr.string()),
)

///|
pub fn contract() -> @signalr.HubContract raise {
  @signalr.HubContract::new(@signalr.HubName::parse("chat"))
  .server(send_message)
  .client(receive_message)
}
