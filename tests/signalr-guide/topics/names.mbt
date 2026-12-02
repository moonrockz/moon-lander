///|
/// The code of the SignalR guides in `docs/guides/signalr`, one file for each
/// guide. `mise run validate:guides` compares them.
fn name(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => abort("not a method name: \{text}")
  }
}
