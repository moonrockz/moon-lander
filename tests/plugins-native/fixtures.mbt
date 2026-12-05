///|
extern "C" fn acme_heartbeat() -> @plugins_abi.ServiceTable = "acme_heartbeat"

///|
extern "C" fn acme_audit() -> @plugins_abi.ServiceTable = "acme_audit"

///|
/// The C heartbeat plugin of `fixtures.c`.
pub fn heartbeat() -> @plugins_abi.NativePlugin raise @plugins_abi.NativePluginError {
  @plugins_abi.NativePlugin::load(acme_heartbeat())
}

///|
/// The C audit plugin of `fixtures.c`.
pub fn audit() -> @plugins_abi.NativePlugin raise @plugins_abi.NativePluginError {
  @plugins_abi.NativePlugin::load(acme_audit())
}
