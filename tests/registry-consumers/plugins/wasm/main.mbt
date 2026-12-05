///|
/// Load a module that is not wasm: the engine refuses it before a call.
async fn main {
  let plugin = @plugins_wasm.WasmPlugin::new(b"not a module")
  let log = @plugins.PluginLog::new((_, _) => ())
  let limit = @lander_core.TimeLimit::seconds(5)
  let connected = try {
    @plugins.Plugin::connect(plugin, log, limit, _ => ())
    true
  } catch {
    _ => false
  }
  guard !connected else { fail("the engine loaded bytes that are not wasm") }
  println("ok")
}
