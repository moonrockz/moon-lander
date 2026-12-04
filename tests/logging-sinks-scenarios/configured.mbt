///|
/// Build a host builder anchored at `dir` that loads `acme.toml` from disk
/// through `@config.file` during host execution and maps `--log-level` to
/// `logging.level`.
fn configured_file_builder(
  dir : String,
  args : Array[String],
) -> @hosting.HostBuilder[@sink_runtime.SessionLogger] raise {
  let root = @lander_core.AbsolutePath::parse(dir)
  @hosting.builder(@lander_core.AppName::parse("acme"), args)
  |> @hosting.content_root(root)
  |> @hosting.working_dir(root)
  |> @hosting.skip_env_source
  |> @hosting.configure(cfg => {
    cfg |> @config.format(@toml.format()) |> @config.file("acme.toml")
  })
  |> @hosting.command(
    name => {
      @hosting_argparse.Command(name, options=[
        @hosting_argparse.OptionArg("log-level"),
      ])
    },
    mappings=[
      @hosting.map(
        @hosting.OverrideOption::parse("log-level"),
        @config.KeyPath::parse("logging.level"),
      ),
    ],
  )
}

///|
async fn configured_help(dir : String) -> Unit {
  let builder = configured_file_builder(dir, ["--help"])
  @hosting_logging.run_configured(builder, (_ctx, logger) => logger, _ => ())
}

///|
async fn configured_bad(dir : String) -> Unit {
  let builder = configured_file_builder(dir, [])
  @hosting_logging.run_configured(builder, (_ctx, logger) => logger, _ => ())
}

///|
async fn configured_cli(dir : String) -> Unit {
  let builder = configured_file_builder(dir, ["--log-level", "Debug"])
  @hosting_logging.run_configured(builder, (_ctx, logger) => logger, ctx => {
    let log = ctx.services
      |> @logging.with_category("morphir.build")
      |> @logging.with_property("RunId", "cfg-1")
    log.debug("CLI override enabled debug", [])
  })
}

///|
async fn configured_signal(dir : String) -> Unit {
  let root = @lander_core.AbsolutePath::parse(dir)
  let session_ref : Ref[@sink_runtime.Session?] = Ref(None)
  let fire_signal = Ref(false)
  let hooks = Ref(0)
  let commands = Ref(0)
  let closed_in_stop = Ref(false)
  let builder = @hosting.builder(@lander_core.AppName::parse("acme"), [])
    |> @hosting.content_root(root)
    |> @hosting.working_dir(root)
    |> @hosting.skip_env_source
    |> @hosting.configure(cfg => {
      cfg |> @config.format(@toml.format()) |> @config.file("acme.toml")
    })
    |> @hosting.service("diagnostic", start=_ => hooks.val += 1, stop=_ => {
      hooks.val += 1
      if session_ref.val is Some(session) {
        let report = session.close()
        closed_in_stop.val = report.closed()
      }
    })
  @hosting_logging.run_configured_with_session(
    builder,
    (_ctx, session) => {
      session_ref.val = Some(session)
      (session.logger() : &@logging.Logger).info("factory.configured", [])
      ()
    },
    ctx => {
      commands.val += 1
      if session_ref.val is Some(session) {
        (session.logger() : &@logging.Logger).info("command.running", [])
      }
      fire_signal.val = true
      while !ctx.cancelled() {
        @async.sleep(10)
      }
    },
    signals=@hosting.SignalProbe::new(() => {
      if fire_signal.val {
        Some(Interrupt)
      } else {
        None
      }
    }),
    completed=(outcome, selected) => {
      say(
        "{\"reason\":\"\{completion_reason(outcome.stop_reason())}\",\"exit_code\":\{selected.to_int()},\"hooks\":\{hooks.val},\"commands\":\{commands.val},\"closed\":\{closed_in_stop.val}}",
      )
    },
  )
}
