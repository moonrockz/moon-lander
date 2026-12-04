///|
fn fixture_dir(name : String) -> @lander.AbsolutePath raise {
  @lander.AbsolutePath::parse(
    @env.current_dir().unwrap() + "/lander-acceptance/fixtures/" + name,
  )
}

///|
fn bounded_cli(
  args : Array[String],
  fixture : String,
  env_vars~ : Map[String, String] = Map([]),
) -> @lander.HostBuilder[Unit] raise {
  let dir = fixture_dir(fixture)
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(args, env_vars~, working_dir=dir)
  // Keep discovery inside the fixture directory so host files never interfere.
  |> @lander.conventions(c => {
    c
    |> @conventions.without(SystemDir)
    |> @conventions.without(UserConfigDir)
    |> @conventions.without(AppHome)
    |> @conventions.boundary(dir.to_string())
  })
}

///|
async test "smallest program accepts --environment and loads acme.toml on native and js" {
  let seen_env = Ref("")
  let seen_format = Ref("")
  let outcome = bounded_cli(["--environment", "Staging"], "env-files")
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      seen_env.val = ctx.environment.environment_name.unwrap().to_string()
      seen_format.val = @config.get_text(ctx.config, "log.format")
    })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_eq(seen_env.val, "Staging")
  assert_eq(seen_format.val, "staging")
}

///|
async test "environment files load only when a name is set and no_environments turns them off" {
  let no_name_env : Ref[@lander.EnvironmentName?] = Ref(None)
  let no_name_format = Ref("")
  let no_name_has_env = Ref(true)
  let outcome_none = bounded_cli([], "env-files")
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      no_name_env.val = ctx.environment.environment_name
      no_name_format.val = @config.get_text(ctx.config, "log.format")
      no_name_has_env.val = ctx.config
        .reports()
        .iter()
        .any(r => r.kind == File(EnvironmentFile))
    })
  assert_eq(outcome_none.exit_code().to_int(), 0)
  assert_true(no_name_env.val is None)
  assert_eq(no_name_format.val, "text")
  assert_false(no_name_has_env.val)

  let var_format = Ref("")
  let outcome_var = bounded_cli([], "env-files", env_vars={
      "ACME_ENVIRONMENT": "Staging",
    })
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      var_format.val = @config.get_text(ctx.config, "log.format")
    })
  assert_eq(outcome_var.exit_code().to_int(), 0)
  assert_eq(var_format.val, "staging")

  let disabled_env = Ref("")
  let disabled_format = Ref("")
  let disabled_has_env = Ref(true)
  let outcome_disabled = bounded_cli([], "env-files", env_vars={
      "ACME_ENVIRONMENT": "Staging",
    })
    |> @lander.no_environments()
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      disabled_env.val = ctx.environment.environment_name.unwrap().to_string()
      disabled_format.val = @config.get_text(ctx.config, "log.format")
      disabled_has_env.val = ctx.config
        .reports()
        .iter()
        .any(r => r.kind == File(EnvironmentFile))
    })
  assert_eq(outcome_disabled.exit_code().to_int(), 0)
  assert_eq(disabled_env.val, "Staging")
  assert_eq(disabled_format.val, "text")
  assert_false(disabled_has_env.val)
}

///|
async test "narrowing formats to toml ignores acme.yaml on disk" {
  let only_toml = Ref(true)
  let found_key = Ref(true)
  let outcome = bounded_cli([], "yaml-only")
    |> @lander.formats(["toml"])
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      for report in ctx.config.reports() {
        for candidate in report.candidates {
          if !candidate.has_suffix(".toml") {
            only_toml.val = false
          }
        }
      }
      found_key.val = ctx.config.get(@config.KeyPath::parse("log.format"))
        is Some(_)
    })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_true(only_toml.val)
  assert_false(found_key.val)

  // Without narrowing, the default linked set loads acme.yaml.
  let loaded_yaml = Ref("")
  let outcome_default = bounded_cli([], "yaml-only")
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      loaded_yaml.val = @config.get_text(ctx.config, "log.format")
    })
  assert_eq(outcome_default.exit_code().to_int(), 0)
  assert_eq(loaded_yaml.val, "yaml")
}

///|
async test "no file present, empty file, one-key partial file, and partial user override on native and js" {
  // 1. No file present
  let no_file = bounded_cli([], "no-file")
    |> @lander.configure(s => {
      s |> @config.defaults({ "log": { "format": "text" } })
    })
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      for report in ctx.config.reports() {
        if report.kind is File(_) {
          assert_eq(report.status, NotFound)
        }
      }
      let shown = @config.show(ctx.config, Toml)
      assert_true(shown.contains("format = \"text\""), msg=shown)
      assert_origin_kind(ctx.config, "log.format", Defaults)
      assert_eq(
        @config.explain(ctx.config, "log.format")[0].1.last().unwrap().kind.report_name(),
        "defaults",
      )
    })
  assert_eq(no_file.exit_code().to_int(), 0)

  // 2. Empty file
  let empty_file = bounded_cli([], "empty-file")
    |> @lander.configure(s => {
      s |> @config.defaults({ "log": { "format": "text" } })
    })
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      let loaded = ctx.config
        .reports()
        .iter()
        .any(r => {
          r.status == Loaded &&
          r.path
          .map(p => p.has_suffix("/empty-file/acme.toml"))
          .unwrap_or(false)
        })
      assert_true(loaded)
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
      assert_origin_kind(ctx.config, "log.format", Defaults)
    })
  assert_eq(empty_file.exit_code().to_int(), 0)

  // 3. One-key partial file
  let partial_file = bounded_cli([], "partial-file")
    |> @lander.configure(s => {
      s |> @config.defaults({ "log": { "format": "text", "level": "info" } })
    })
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      assert_eq(@config.get_text(ctx.config, "log.level"), "debug")
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
      assert_origin_kind(ctx.config, "log.format", Defaults)
      let level_origin = @config.explain(ctx.config, "log.level")[0].1
        .last()
        .unwrap()
      assert_true(
        level_origin.location
        .map(p => p.has_suffix("/partial-file/acme.toml"))
        .unwrap_or(false),
      )
    })
  assert_eq(partial_file.exit_code().to_int(), 0)

  // 4. Partial user override
  let partial_user = bounded_cli([], "partial-user")
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      assert_eq(@config.get_text(ctx.config, "log.level"), "debug")
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
    })
  assert_eq(partial_user.exit_code().to_int(), 0)
}
