///|
struct EmbeddedApp {
  log : Array[String]
}

///|
impl @lander.Program for EmbeddedApp with fn run(self, ctx) {
  self.log.push("embedded:\{ctx.environment.application_name}")
}

///|
fn empty_tree() -> @config.FileTree {
  @config.FileTree::new(complete=true)
}

///|
test "embedded build after other steps and Program match lambda form on wasm and wasm-gc" {
  let log_app = []
  let outcome_app = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(empty_tree())
    |> @lander.service("early", start=_ => log_app.push("early.start"), stop=_ => {
      log_app.push("early.stop")
    })
    |> @lander.build(_ => EmbeddedApp::{ log: log_app, })
    |> @hosting.build_ready
    |> @hosting.run_embedded_app

  let log_lambda = []
  let outcome_lambda = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @lander.files(empty_tree())
    |> @lander.service("early", start=_ => log_lambda.push("early.start"), stop=_ => {
      log_lambda.push("early.stop")
    })
    |> @lander.build(_ => EmbeddedApp::{ log: log_lambda, })
    |> @hosting.build_ready
    |> @hosting.run_embedded(ctx => @lander.Program::run(ctx.services, ctx))

  assert_eq(outcome_app.exit_code(), outcome_lambda.exit_code())
  assert_eq(outcome_app.exit_code().to_int(), 0)
  assert_eq(log_app, log_lambda)
  assert_eq(log_app, ["early.start", "embedded:acme", "early.stop"])
}

///|
test "embedded lander.run executes cleanly on wasm and wasm-gc without exiting" {
  let ran = Ref(false)
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander.AbsolutePath::root(),
  )
  |> @lander.files(empty_tree())
  |> @lander.run(ctx => {
    ran.val = true
    ctx.lifetime.stop_application()
  })
  assert_true(ran.val)
}

///|
test "embedded bare builder without factory fails with MissingServicesFactory" {
  let outcome = "acme"
    |> @lander.AppName::parse
    |> @hosting.builder(
      [],
      env_vars=({} : Map[String, String]),
      working_dir=@lander.AbsolutePath::root(),
    )
    |> @hosting.files(empty_tree())
    |> @hosting.build_ready
    |> @hosting.run_embedded((_ : @lander.Context[String]) => ())
  assert_eq(outcome.exit_code().to_int(), 1)
}

///|
/// Suspend with no event loop, as a command that waits does on wasm.
async fn[T] suspend_here(
  register : ((T) -> Unit) -> Unit,
) -> T noraise + nocancel = "%async.suspend"

///|
test "lander.run on wasm keeps the embedded driver, so a command that waits fails with code 1" {
  let reports = []
  let held : Array[() -> Unit] = []
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander.AbsolutePath::root(),
  )
  |> @lander.files(empty_tree())
  |> @lander.error_report((error, code) => {
    reports.push((error is @hosting.CommandSuspended, code.to_int()))
  })
  |> @lander.run(_ => suspend_here(wake => held.push(() => wake(()))))
  assert_eq(reports, [(true, 1)])
}
