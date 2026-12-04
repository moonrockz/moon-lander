///|
/// Build a host builder anchored at `dir` with an in-memory TOML source and
/// `--log-level` mapped to `logging.level`.
fn configured_builder(
  dir : String,
  args : Array[String],
  toml_text : String,
) -> @hosting.HostBuilder[@sink_runtime.SessionLogger] raise {
  let root = @lander_core.AbsolutePath::parse(dir)
  let parsed = @config.parse_file([@toml.format()], "acme.toml", toml_text)
  @hosting.builder(@lander_core.AppName::parse("acme"), args)
  |> @hosting.content_root(root)
  |> @hosting.working_dir(root)
  |> @hosting.skip_env_source
  |> @hosting.configure(cfg => {
    cfg |> @config.add(@config.ConfigSource::parsed_file("acme.toml", parsed))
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
  let builder = configured_builder(
    dir,
    ["--help"],
    (
      #|[logging.files.main]
      #|directory = "logs"
    ),
  )
  @hosting_logging.run_configured(builder, (_ctx, logger) => logger, _ => ())
}

///|
async fn configured_bad(dir : String) -> Unit {
  let builder = configured_builder(
    dir,
    [],
    (
      #|[logging.console]
      #|colour = "always"
      #|
      #|[logging.files.main]
      #|directory = "logs"
    ),
  )
  @hosting_logging.run_configured(builder, (_ctx, logger) => logger, _ => ())
}

///|
async fn configured_cli(dir : String) -> Unit {
  let builder = configured_builder(
    dir,
    ["--log-level", "Debug"],
    (
      #|[logging]
      #|level = "Warning"
      #|include_context = true
      #|
      #|[logging.console]
      #|color = "never"
      #|
      #|[logging.files.main]
      #|directory = "logs"
      #|format = "jsonl"
      #|json_properties = "named_object"
      #|rolling = "daily"
    ),
  )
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
  let parsed = @config.parse_file(
    [@toml.format()],
    "acme.toml",
    (
      #|[logging]
      #|level = "Information"
      #|
      #|[logging.console]
      #|enabled = false
      #|
      #|[logging.files.main]
      #|directory = "logs"
      #|rolling = "daily"
    ),
  )
  let session_ref : Ref[@sink_runtime.Session?] = Ref(None)
  let builder = @hosting.builder(@lander_core.AppName::parse("acme"), [])
    |> @hosting.content_root(root)
    |> @hosting.working_dir(root)
    |> @hosting.skip_env_source
    |> @hosting.configure(cfg => {
      cfg |> @config.add(@config.ConfigSource::parsed_file("acme.toml", parsed))
    })
    |> @hosting.service("diagnostic", stop=_ => {
      if session_ref.val is Some(session) {
        ignore(session.close())
      }
    })
  @hosting_logging.run_configured_with_session(
    builder,
    (_ctx, session) => {
      session_ref.val = Some(session)
      (session.logger() : &@logging.Logger).info("factory.configured", [])
      ()
    },
    _ => (),
    signals=@hosting.SignalProbe::new(() => Some(Interrupt)),
    completed=(outcome, selected) => {
      say(
        "{\"reason\":\"\{completion_reason(outcome.stop_reason())}\",\"exit_code\":\{selected.to_int()}}",
      )
    },
  )
}
