///|
struct RecordedApp {
  log : Array[String]
  label : String
}

///|
impl @lander.Program for RecordedApp with fn run(self, ctx) {
  self.log.push("program:\{self.label}:\{ctx.services.label}")
}

///|
fn tree_with(entries : Array[(String, String)]) -> @config.FileTree {
  let listings : Map[String, Array[@config.DirEntry]] = Map([])
  let mut tree = @config.FileTree::new(complete=true)
  for entry in entries {
    let (path, content) = entry
    let parsed = @config.FileTreePath::parse(path) catch {
      _ => abort("invalid test fixture path \{path}")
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
      _ => abort("invalid test fixture dir \{dir}")
    }
    tree = tree.with_listing(parsed, list)
  }
  tree
}

///|
async test "cli runs services in registration and reverse order with default Unit services" {
  let log = []
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(tree_with([]))
    |> @lander.service("greeter", start=_ => log.push("greeter started"), stop=_ => {
      log.push("greeter stopped")
    })
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      let _ : Unit = ctx.services
      log.push("hello")
    })
  assert_eq(outcome.exit_code(), @lander.ExitCode::success())
  assert_eq(log, ["greeter started", "hello", "greeter stopped"])
}

///|
async test "cli starting environment is a typed default below the run variable" {
  let production = @lander.EnvironmentName::parse("Production")
  for
    (vars, expected) in [
      ({ "ACME_ENVIRONMENT": "Staging" }, "Staging"),
      ({}, "Production"),
    ] {
    let names = []
    let result = "acme"
      |> @lander.AppName::parse
      |> @lander.cli(
        [],
        env_vars=vars,
        working_dir=@lander.AbsolutePath::root(),
        environment=production,
      )
      |> @lander.files(tree_with([]))
      |> @lander.build(b => {
        names.push(b.environment.environment_name.unwrap().to_string())
        ()
      })
      |> @hosting.build_ready
      |> @hosting.run(ctx => {
        assert_eq(
          ctx.environment.environment_name.unwrap().to_string(),
          expected,
        )
        assert_eq(names, [expected])
      })
    assert_eq(result.exit_code().to_int(), 0)
  }
}

///|
async test "cli enables standard flags by default and bare builder keeps them off" {
  let seen = Ref("")
  let batteries = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      ["--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(tree_with([]))
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      seen.val = ctx.environment.environment_name.unwrap().to_string()
    })
  assert_eq(batteries.exit_code().to_int(), 0)
  assert_eq(seen.val, "Staging")

  let bare = "acme"
    |> @lander.AppName::parse
    |> @hosting.builder(
      ["--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @hosting.files(tree_with([]))
    |> @hosting.build(_ => ())
    |> @hosting.run(_ => ())
  assert_eq(bare.exit_code().to_int(), 2)
}

///|
async test "no_standard_flags turns off the default flags" {
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      ["--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.no_standard_flags()
    |> @lander.files(tree_with([]))
    |> @hosting.build_ready
    |> @hosting.run(_ => ())
  assert_eq(outcome.exit_code().to_int(), 2)
}

///|
async test "custom command composes active standard flags and respects no_standard_flags" {
  let seen = Ref("")
  let saw_all = Ref(false)
  let removed_env = Ref(false)
  let custom = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      ["build", "--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.command((name, standard) => {
      saw_all.val = standard.contains(Environment) &&
        standard.contains(Config) &&
        standard.contains(Isolated) &&
        standard.contains(Project)
      let without_env = standard.without(Environment)
      removed_env.val = !without_env.contains(Environment)
      @hosting_argparse.Command(
        name,
        options=without_env.options() +
          [
            @hosting_argparse.OptionArg(
              "environment",
              long="environment",
              global=true,
            ),
          ],
        flags=without_env.flags(),
        subcommands=[@hosting_argparse.Command("build")],
      )
    })
    |> @lander.files(tree_with([]))
    |> @hosting.build_ready
    |> @hosting.run(ctx => {
      assert_true(ctx.args.subcommand is Some(("build", _)))
      seen.val = ctx.environment.environment_name.unwrap().to_string()
    })
  assert_eq(custom.exit_code().to_int(), 0)
  assert_true(saw_all.val)
  assert_true(removed_env.val)
  assert_eq(seen.val, "Staging")

  let saw_empty = Ref(false)
  let disabled = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      ["build", "--environment", "Staging"],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.command((name, standard) => {
      saw_empty.val = standard.options().is_empty() &&
        standard.flags().is_empty()
      @hosting_argparse.Command(
        name,
        options=standard.options(),
        flags=standard.flags(),
        subcommands=[@hosting_argparse.Command("build")],
      )
    })
    |> @lander.no_standard_flags()
    |> @lander.files(tree_with([]))
    |> @hosting.build_ready
    |> @hosting.run(_ => ())
  assert_eq(disabled.exit_code().to_int(), 2)
  assert_true(saw_empty.val)
}

///|
async test "unknown format name fails before any file read with code 1 and names linked formats" {
  let reports : Array[(String, Int32)] = []
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.formats(["xml"])
    |> @lander.error_report((err, code) => {
      let text = match err {
        @lander.HostError::_ as e => e.message()
        _ => err.to_string()
      }
      reports.push((text, code.to_int()))
    })
    |> @hosting.build_ready
    |> @hosting.run(_ => ())
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_eq(reports.length(), 1)
  let (message, code) = reports[0]
  assert_eq(code, 1)
  assert_true(message.contains("xml"))
  assert_true(message.contains("TOML"))
  assert_true(message.contains("YAML"))
  assert_true(message.contains("JSON5"))
  assert_true(message.contains("Ion"))
}

///|
async test "build after other steps preserves timeout, settings, and pre-build service order" {
  let log = []
  let factory_calls = Ref(0)
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(tree_with([]))
    |> @lander.shutdown_timeout(@lander.TimeLimit::seconds(5))
    |> @lander.service(
      "early",
      start=ctx => {
        let _ : Unit = ctx.services
        log.push("early.start")
      },
      stop=_ => log.push("early.stop"),
    )
    |> @lander.build(_ => {
      factory_calls.val += 1
      "svc-ok"
    })
    |> @lander.service(
      "late",
      start=ctx => log.push("late.start:\{ctx.services}"),
      stop=ctx => log.push("late.stop:\{ctx.services}"),
    )
    |> @hosting.build_ready
    |> @hosting.run(ctx => log.push("cmd:\{ctx.services}"))
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_eq(factory_calls.val, 1)
  assert_eq(log, [
    "early.start", "late.start:svc-ok", "cmd:svc-ok", "late.stop:svc-ok", "early.stop",
  ])
}

///|
async test "bare builder without factory passed to build_ready fails with MissingServicesFactory" {
  let reports : Array[String] = []
  let hooks_ran = Ref(false)
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @hosting.builder(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @hosting.service("s", start=_ => hooks_ran.val = true)
    |> @hosting.error_report((err, _) => {
      match err {
        @lander.HostError::MissingServicesFactory as e =>
          reports.push(e.message())
        _ => ()
      }
    })
    |> @hosting.build_ready
    |> @hosting.run((_ : @lander.Context[String]) => ())
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_false(hooks_ran.val)
  assert_eq(reports.length(), 1)
}

///|
async test "Program trait and run_app match the lambda form" {
  let log_app = []
  let outcome_app = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(tree_with([]))
    |> @lander.service("a", start=_ => log_app.push("a.start"), stop=_ => {
      log_app.push("a.stop")
    })
    |> @lander.build(_ => RecordedApp::{ log: log_app, label: "v1", })
    |> @hosting.build_ready
    |> @hosting.run_app

  let log_lambda = []
  let outcome_lambda = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(tree_with([]))
    |> @lander.service("a", start=_ => log_lambda.push("a.start"), stop=_ => {
      log_lambda.push("a.stop")
    })
    |> @lander.build(_ => RecordedApp::{ log: log_lambda, label: "v1", })
    |> @hosting.build_ready
    |> @hosting.run(ctx => @lander.Program::run(ctx.services, ctx))

  assert_eq(outcome_app.exit_code(), outcome_lambda.exit_code())
  assert_eq(log_app, log_lambda)
  assert_eq(log_app, ["a.start", "program:v1:v1", "a.stop"])
}
