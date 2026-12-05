///|
/// A logger that keeps the message of each event, so the program writes the lines with
/// the async standard output.
priv struct Lines {
  lines : Array[String]
}

///|
impl @logging.Logger for Lines with fn log(self, event) {
  self.lines.push(event.message())
}

///|
/// Write the kept lines and forget them.
async fn Lines::flush(self : Lines) -> Unit {
  for line in self.lines {
    @stdio.stdout.text.write(line + "\n")
  }
  self.lines.clear()
}

///|
async fn main {
  let args = @env.args()
  if args.get(1) is Some("worker") {
    @plugins_worker.serve(@conformance.heartbeat())
    return
  }
  guard args.get(1) is Some(path) else {
    @stdio.stderr.text.write(
      "usage: plugins-mixed-host <path of this program>\n",
    )
    @env.exit(2)
  }
  let lines = Lines::{ lines: [], }
  let interval = @lander_core.TimeLimit::seconds(60)
  let worker = @plugins_process.WorkerPlugin::new(
    @lander_core.AbsolutePath::parse(path),
    args=["worker"],
  )
  @plugins_hosting.with_plugins(plugins => {
    let host = @hosting.builder(
        @lander_core.AppName::parse("mixed-host"),
        [],
        env_vars=({} : Map[String, String]),
        working_dir=@lander_core.AbsolutePath::root(),
      )
      |> @hosting.files(@config.FileTree::new())
      |> @plugins_hosting.plugin_service(
        plugins,
        "moonbit",
        @conformance.heartbeat(),
        settings=_ => @conformance.settings(interval),
        logger=lines,
      )
      |> @plugins_hosting.plugin_service(
        plugins,
        "wasm",
        @plugins_wasm.WasmPlugin::new(@wasm_guests.heartbeat_module()),
        settings=_ => @conformance.settings(interval),
        logger=lines,
      )
      |> @plugins_hosting.plugin_service(
        plugins,
        "native",
        @native_fixtures.heartbeat(),
        settings=_ => @conformance.settings(interval),
        logger=lines,
      )
      |> @plugins_hosting.plugin_service(
        plugins,
        "worker",
        worker,
        settings=_ => @conformance.settings(interval),
        logger=lines,
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(
      host,
      _ => {
        lines.flush()
        @stdio.stdout.text.write("ready\n")
        @async.sleep(60000)
      },
      finalize=code => {
        lines.flush()
        code
      },
    )
  })
}
