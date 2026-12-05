///|
/// Host one plugin, send it one event, and stop the host.
async fn main {
  let ping = @plugins.EventName::parse("ping")
  let description = @plugins.Description::new(
    @plugins.PluginName::parse("pinger"),
    @plugins.PluginVersion::parse("1.0.0"),
    [ping],
  )
  let plugin = @plugins.Service::new(description, (_, _) => {
    @plugins.RunningService::new(Idle, handle=(_, payload) => (Idle, payload))
  })
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("consumer"), [])
      |> @plugins_hosting.plugin_service(plugins, "pinger", plugin, started=plugin => {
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
