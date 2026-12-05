///|
/// A logger that prints each entry of the host and its plugins.
priv struct Console {}

///|
impl @logging.Logger for Console with fn log(_self, event) {
  println(event.to_line())
}

///|
/// The heartbeat module with at most 4 MiB of memory and no other authority.
fn heartbeat_plugin(module_ : Bytes) -> @plugins_wasm.WasmPlugin raise {
  @plugins_wasm.WasmPlugin::new(module_).memory(
    @plugins_wasm.MemoryLimit::pages(64),
  )
}

///|
async fn main {
  guard @env.args().get(1) is Some(path) else {
    println("usage: pulse <path of heartbeat.wasm>")
    return
  }
  let module_ = @fs.read_binary(path)
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        heartbeat_plugin(module_),
        settings=_ => b"1s",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let beats = running.val.unwrap().send(@heartbeat.count_event(), b"")
      println("The module counted \{@utf8.decode(beats)} beats")
    })
  })
}
