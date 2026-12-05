///|
/// A logger that prints each entry of the host and its plugins.
priv struct Console {}

///|
impl @logging.Logger for Console with fn log(_self, event) {
  println(event.to_line())
}

///|
async fn main {
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        @heartbeat.heartbeat(),
        settings=_ => b"1s",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let beats = running.val.unwrap().send(@heartbeat.count_event(), b"")
      println("The plugin counted \{@utf8.decode(beats)} beats")
    })
  })
}
