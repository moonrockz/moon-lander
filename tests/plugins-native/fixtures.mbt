///|
extern "C" fn acme_heartbeat() -> @plugins_abi.ServiceTable = "acme_heartbeat"

///|
/// The C heartbeat plugin of `fixtures.c`.
pub fn heartbeat() -> @plugins_abi.NativePlugin raise @plugins_abi.NativePluginError {
  @plugins_abi.NativePlugin::load(acme_heartbeat())
}
