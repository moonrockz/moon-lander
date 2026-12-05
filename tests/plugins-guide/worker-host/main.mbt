///|
/// A logger that prints each entry of the host and its plugins.
priv struct Console {}

///|
impl @logging.Logger for Console with fn log(_self, event) {
  println(event.to_line())
}

///|
/// The variables that the worker gets. It gets no other variable of the host.
fn worker_environment() -> @plugins_process.WorkerEnvironment raise {
  @plugins_process.WorkerEnvironment::empty().set("PULSE_REGION", "eu-west")
}

///|
async fn main {
  let args = @env.args()
  // The worker mode: the host starts this program again with the argument `worker`.
  if args.get(1) is Some("worker") {
    @plugins_worker.serve(@heartbeat.heartbeat())
    return
  }
  guard args.get(1) is Some(path) else {
    println("usage: pulse <the absolute path of this program>")
    return
  }
  let worker = @plugins_process.WorkerPlugin::new(
    @lander_core.AbsolutePath::parse(path),
    args=["worker"],
    environment=worker_environment(),
  )
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        worker,
        settings=_ => b"1s",
        call_limit=@lander_core.TimeLimit::millis(500),
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let plugin = running.val.unwrap()
      let beats = plugin.send(@heartbeat.count_event(), b"")
      println("The worker counted \{@utf8.decode(beats)} beats")
      if plugin.enforcement() is Enforced {
        println("The host ends a call at the call limit")
      }
    })
  })
}
