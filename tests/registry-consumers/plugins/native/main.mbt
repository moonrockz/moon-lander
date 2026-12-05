///|
extern "C" fn consumer_echo() -> @plugins_abi.ServiceTable = "consumer_echo"

///|
/// Host the linked C plugin, send it one event, and stop the host.
async fn main {
  let ping = @plugins.EventName::parse("ping")
  let plugin = @plugins_abi.NativePlugin::load(consumer_echo())
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("consumer"), [])
      |> @plugins_hosting.plugin_service(plugins, "echo", plugin, started=plugin => {
        running.val = Some(plugin)
      })
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => {
      assert_eq(running.val.unwrap().send(ping, b"pong"), b"pong")
    })
  })
  assert_true(outcome.stop_reason() is Completed)
  println("ok")
}
