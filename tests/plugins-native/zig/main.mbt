///|
/// The program of `mise run check:plugins`: it links the Zig libraries of this directory, runs
/// the conformance suite with the Zig heartbeat, and runs a host with the Zig pulse plugin, whose
/// thread asks for a tick. The check writes its `moon.pkg` with the link flags of the system.

///|
extern "C" fn zig_heartbeat() -> @plugins_abi.ServiceTable = "zig_heartbeat"

///|
extern "C" fn zig_pulse() -> @plugins_abi.ServiceTable = "zig_pulse"

///|
async fn main {
  let heartbeat = @plugins_abi.NativePlugin::load(zig_heartbeat())
  for scenario in @conformance.scenarios() {
    scenario.check_plugin(heartbeat)
  }
  println("The Zig heartbeat passes the conformance suite.")
  let pulse = @plugins_abi.NativePlugin::load(zig_pulse())
  let count = @plugins.EventName::parse("pulse.count")
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(
        @lander_core.AppName::parse("zig-host"),
        [],
        env_vars=({} : Map[String, String]),
        working_dir=@lander_core.AbsolutePath::root(),
      )
      |> @hosting.files(@config.FileTree::new())
      |> @plugins_hosting.plugin_service(
        plugins,
        "pulse",
        pulse,
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => {
      let plugin = running.val.unwrap()
      let started = @async.now()
      while plugin.send(count, b"") != b"1" {
        guard @async.now() - started < 1000L else {
          fail("the thread of the pulse plugin gave no tick")
        }
        @async.sleep(10)
      }
    })
  })
  guard outcome.exit_code() == @hosting.ExitCode::success() else {
    fail("the host with the pulse plugin failed")
  }
  println("The thread of the Zig pulse plugin asked for a tick.")
}
