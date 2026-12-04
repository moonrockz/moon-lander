///|
fn complete_tree(entries : Array[(String, String)]) -> @config.FileTree {
  let listings : Map[String, Array[@config.DirEntry]] = Map([])
  let mut tree = @config.FileTree::new(complete=true)
  for entry in entries {
    let (path, content) = entry
    let parsed = @config.FileTreePath::parse(path) catch {
      _ => abort("invalid fixture path \{path}")
    }
    tree = tree.with_file(parsed, content)
    let rest = path[1:].to_owned()
    let parts = rest.split("/").map(p => p.to_owned()).collect()
    let mut dir = "/"
    for i, part in parts {
      let item : @config.DirEntry = {
        name: part,
        kind: if i == parts.length() - 1 {
          File
        } else {
          Directory
        },
      }
      let list = listings.get(dir).unwrap_or([])
      if !list.contains(item) {
        list.push(item)
      }
      listings[dir] = list
      dir = if dir == "/" { "/\{part}" } else { "\{dir}/\{part}" }
    }
  }
  for dir, list in listings {
    let parsed = @config.FileTreePath::parse(dir) catch {
      _ => abort("invalid fixture dir \{dir}")
    }
    tree = tree.with_listing(parsed, list)
  }
  tree
}

///|
test "smallest program accepts --environment and loads acme.toml on wasm and wasm-gc" {
  let tree = complete_tree([("/w/acme.toml", "[log]\nformat = \"text\"\n")])
  let seen_env = Ref("")
  let seen_format = Ref("")
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      ["--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.files(tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      seen_env.val = ctx.environment.environment_name.unwrap().to_string()
      seen_format.val = @config.get_text(ctx.config, "log.format")
    })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_eq(seen_env.val, "Staging")
  assert_eq(seen_format.val, "text")
}

///|
test "environment files under batteries entry load only when a name is set" {
  let tree = complete_tree([
    ("/w/acme.toml", "[log]\nformat = \"text\"\n"),
    ("/w/acme.Staging.toml", "[log]\nformat = \"staging\"\n"),
  ])
  // No name gives no environment file.
  let no_name_env : Ref[@lander.EnvironmentName?] = Ref(None)
  let no_name_format = Ref("")
  let no_name_has_env_source = Ref(true)
  let outcome_none = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.files(tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      no_name_env.val = ctx.environment.environment_name
      no_name_format.val = @config.get_text(ctx.config, "log.format")
      no_name_has_env_source.val = ctx.config
        .reports()
        .iter()
        .any(r => r.kind == File(EnvironmentFile))
    })
  assert_eq(outcome_none.exit_code().to_int(), 0)
  assert_true(no_name_env.val is None)
  assert_eq(no_name_format.val, "text")
  assert_false(no_name_has_env_source.val)

  // Variable selects the environment file.
  let var_format = Ref("")
  let outcome_var = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars={ "ACME_ENVIRONMENT": "Staging" },
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.files(tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      var_format.val = @config.get_text(ctx.config, "log.format")
    })
  assert_eq(outcome_var.exit_code().to_int(), 0)
  assert_eq(var_format.val, "staging")

  // no_environments keeps HostEnvironment name but skips environment-file source.
  let disabled_env = Ref("")
  let disabled_format = Ref("")
  let disabled_has_env_source = Ref(true)
  let outcome_disabled = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars={ "ACME_ENVIRONMENT": "Staging" },
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.no_environments()
    |> @lander.files(tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      disabled_env.val = ctx.environment.environment_name.unwrap().to_string()
      disabled_format.val = @config.get_text(ctx.config, "log.format")
      disabled_has_env_source.val = ctx.config
        .reports()
        .iter()
        .any(r => r.kind == File(EnvironmentFile))
    })
  assert_eq(outcome_disabled.exit_code().to_int(), 0)
  assert_eq(disabled_env.val, "Staging")
  assert_eq(disabled_format.val, "text")
  assert_false(disabled_has_env_source.val)
}

///|
test "narrow formats and replace conventions on wasm and wasm-gc" {
  let yaml_tree = complete_tree([("/w/acme.yaml", "log:\n  format: yaml\n")])
  let only_toml_candidates = Ref(true)
  let project_not_found = Ref(false)
  let has_log_format = Ref(true)
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.formats(["toml"])
    |> @lander.files(yaml_tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      for report in ctx.config.reports() {
        for candidate in report.candidates {
          if !candidate.has_suffix(".toml") {
            only_toml_candidates.val = false
          }
        }
        if report.kind == File(Workspace) || report.kind == File(Member) {
          if report.status == NotFound {
            project_not_found.val = true
          }
        }
      }
      has_log_format.val = ctx.config.get(@config.KeyPath::parse("log.format"))
        is Some(_)
    })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_true(only_toml_candidates.val)
  assert_true(project_not_found.val)
  assert_false(has_log_format.val)

  // Replace convention set so /etc/acme/acme.toml is never loaded.
  let system_tree = complete_tree([
    ("/etc/acme/acme.toml", "[log]\nformat = \"system\"\n"),
  ])
  let loaded_system = Ref(true)
  let outcome_conv = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.configure(s => s |> @config.platform(Linux))
    |> @lander.conventions(_ => @conventions.base("acme"))
    |> @lander.files(system_tree)
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      loaded_system.val = ctx.config
        .reports()
        .iter()
        .any(r => r.path == Some("/etc/acme/acme.toml"))
    })
  assert_eq(outcome_conv.exit_code().to_int(), 0)
  assert_false(loaded_system.val)
}

///|
test "no file present, empty file, partial file, and partial user override on wasm and wasm-gc" {
  // 1. No file present
  let no_file_outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars={ "HOME": "/home/test" },
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.configure(s => {
      s
      |> @config.platform(Linux)
      |> @config.defaults({ "log": { "format": "text" } })
    })
    |> @lander.files(complete_tree([]))
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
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
  assert_eq(no_file_outcome.exit_code().to_int(), 0)

  // 2. Empty file
  let empty_file_outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.configure(s => {
      s |> @config.defaults({ "log": { "format": "text" } })
    })
    |> @lander.files(complete_tree([("/w/acme.toml", "")]))
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      let project_loaded = ctx.config
        .reports()
        .iter()
        .any(r => r.path == Some("/w/acme.toml") && r.status == Loaded)
      assert_true(project_loaded)
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
      assert_origin_kind(ctx.config, "log.format", Defaults)
    })
  assert_eq(empty_file_outcome.exit_code().to_int(), 0)

  // 3. One-key partial file
  let partial_outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.configure(s => {
      s |> @config.defaults({ "log": { "format": "text", "level": "info" } })
    })
    |> @lander.files(
      complete_tree([("/w/acme.toml", "[log]\nlevel = \"debug\"\n")]),
    )
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      assert_eq(@config.get_text(ctx.config, "log.level"), "debug")
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
      assert_origin_kind(ctx.config, "log.format", Defaults)
      let level_origin = @config.explain(ctx.config, "log.level")[0].1
        .last()
        .unwrap()
      assert_eq(level_origin.location, Some("/w/acme.toml"))
    })
  assert_eq(partial_outcome.exit_code().to_int(), 0)

  // 4. Partial user override
  let user_outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::parse("/w"),
    )
    |> @lander.files(
      complete_tree([
        ("/w/acme.toml", "[log]\nformat = \"text\"\nlevel = \"info\"\n"),
        ("/w/acme.user.toml", "[log]\nlevel = \"debug\"\n"),
      ]),
    )
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => {
      assert_eq(@config.get_text(ctx.config, "log.level"), "debug")
      assert_eq(@config.get_text(ctx.config, "log.format"), "text")
    })
  assert_eq(user_outcome.exit_code().to_int(), 0)
}
