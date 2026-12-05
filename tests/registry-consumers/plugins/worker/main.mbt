///|
/// Start a worker program that does not exist: the start fails and names the program. With
/// the argument `worker`, the program is a worker that serves a MoonBit plugin.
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
  if @env.args().get(1) is Some("worker") {
    @plugins_worker.serve(plugin)
    return
  }
  let missing = @lander_core.AbsolutePath::parse("/no/such/worker-program")
  let worker = @plugins_process.WorkerPlugin::new(missing, args=["worker"])
  let log = @plugins.PluginLog::new((_, _) => ())
  let limit = @lander_core.TimeLimit::seconds(5)
  let text = try {
    @plugins.Plugin::connect(worker, log, limit, _ => ())
    "the missing program started"
  } catch {
    error => error.to_string()
  }
  guard text.contains("worker-program") else { fail(text) }
  println("ok")
}
