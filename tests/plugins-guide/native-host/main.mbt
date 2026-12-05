///|
/// A logger that prints each entry of the host and its plugins.
priv struct Console {}

///|
impl @logging.Logger for Console with fn log(_self, event) {
  println(event.to_line())
}

///|
/// The entry function of the C heartbeat in `heartbeat.c`.
extern "C" fn pulse_heartbeat() -> @plugins_abi.ServiceTable = "pulse_heartbeat"

///|
async fn main {
  let heartbeat = @plugins_abi.NativePlugin::load(pulse_heartbeat())
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        heartbeat,
        settings=_ => b"1000",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let count = @plugins.EventName::parse("heartbeat.count")
      let beats = running.val.unwrap().send(count, b"")
      println("The C plugin counted \{@utf8.decode(beats)} beats")
    })
  })
}
