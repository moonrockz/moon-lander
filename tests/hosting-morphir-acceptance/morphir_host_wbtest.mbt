///|
priv struct MorphirServices {
  flushes : Ref[Int32]
  log_format : String
  verbosity : Int32
  reports : Array[@config.SourceReport]
}

///|
priv suberror MorphirCommandError {
  BuildFailed
}

///|
fn morphir_builder(
  args : Array[String],
  env_vars~ : Map[String, String] = Map([]),
  working_dir~ : @lander_core.AbsolutePath = @lander_core.AbsolutePath::parse(
    @preset.root,
  ) catch {
    _ => abort("preset root is a valid absolute path")
  },
  files? : @config.FileTree,
) -> @hosting.HostBuilder[MorphirServices] raise {
  let builder : @hosting.HostBuilder[MorphirServices] = "morphir"
    |> @lander_core.AppName::parse
    |> @hosting.builder(args, env_vars~, working_dir~)
    |> @hosting.env_prefix(@lander_core.EnvPrefix::parse("MORPHIR"))
    |> @hosting.reserve_env(["MORPHIR_LOG_DIR"])
    |> @hosting_argparse.command(
      name => {
        @hosting_argparse.Command(
          name,
          options=[
            @hosting_argparse.environment_option(),
            @hosting_argparse.config_option(),
            @hosting_argparse.project_option(),
            @hosting_argparse.OptionArg(
              "log-format",
              long="log-format",
              global=true,
            ),
          ],
          flags=[
            @hosting_argparse.isolated_flag(),
            @hosting_argparse.FlagArg(
              "verbose",
              short='v',
              action=Count,
              global=true,
            ),
          ],
          subcommands=[
            @hosting_argparse.Command("build"),
            @hosting_argparse.Command("workspace"),
          ],
        )
      },
      mappings=[
        @hosting_argparse.map(
          @hosting_argparse.OverrideOption::parse("log-format"),
          @config.KeyPath::parse("log.format"),
        ),
        @hosting_argparse.map(
          @hosting_argparse.OverrideOption::parse("verbose"),
          @config.KeyPath::parse("log.verbosity"),
          action=Count,
        ),
      ],
    )
    |> @hosting.configure(sources => {
      @preset.formats().fold(init=sources |> @config.platform(Linux), (b, fmt) => {
        b |> @config.format(fmt)
      })
      |> @config.defaults({
        "log": { "format": "text", "verbosity": 0 },
        "workspace": { "out_dir": ".morphir/out" },
        "ir": { "format_version": 4 },
      })
    })
    |> @hosting.conventions(_ => @preset.morphir())
    |> @hosting.service("telemetry", stopping=ctx => {
      ctx.services.flushes.val += 1
    })
    |> @hosting.shutdown_timeout(@lander_core.TimeLimit::seconds(5))
    |> @hosting.error_report((_, _) => ())
  match files {
    Some(tree) => builder |> @hosting.files(tree)
    None => builder
  }
}

///|
fn morphir_factory(
  flushes : Ref[Int32],
) -> (@hosting.BuildContext) -> MorphirServices raise {
  b => {
    flushes,
    log_format: @config.get_text(b.config, "log.format"),
    verbosity: @config.bind(b.config, "log.verbosity"),
    reports: b.config.reports(),
  }
}

///|
fn morphir_fixture_tree() -> @config.FileTree {
  @preset.tree([
    (
      "morphir.toml", "[log]\nformat = \"file\"\nverbosity = 1\n[ir]\nformat_version = 4\n",
    ),
  ])
}
