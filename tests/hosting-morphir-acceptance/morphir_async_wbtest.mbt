///|
async test "Morphir-shape host verifies exit codes 0, 1, 2, 130, overrides, reserved env, and one flush per run" {
  let tree = morphir_fixture_tree()
  let working_dir = @lander_core.AbsolutePath::root()
  let clean_builder = (args, env_vars) => {
    morphir_builder(args, env_vars~, working_dir~, files=tree)
    |> @hosting.conventions(c => {
      c
      |> @conventions.without(SystemDir)
      |> @conventions.without(UserConfigDir)
      |> @conventions.without(AppHome)
      |> @conventions.boundary("/")
    })
  }

  // Code 0: overrides beat env var; MORPHIR_LOG_DIR is reserved; one flush.
  let flushes_ok = Ref(0)
  let ok = clean_builder(["build", "--log-format", "json", "-vv"], {
      "MORPHIR_LOG_DIR": "/var/log/morphir",
      "MORPHIR_LOG__FORMAT": "env",
    })
    |> @hosting.build(morphir_factory(flushes_ok))
    |> @hosting.run(ctx => {
      assert_true(ctx.args.subcommand is Some(("build", _)))
      assert_eq(ctx.services.log_format, "json")
      assert_eq(ctx.services.verbosity, 2)
      assert_true(ctx.config.get(@config.KeyPath::parse("log_dir")) is None)
      let has_overrides_700 = ctx.services.reports
        .iter()
        .any(r => r.kind == Overrides && r.priority == 700)
      assert_true(has_overrides_700)
    })
  assert_eq(ok.exit_code().to_int(), 0)
  assert_eq(flushes_ok.val, 1)

  // Code 1: unhandled command failure still flushes telemetry once.
  let flushes_fail = Ref(0)
  let failed = clean_builder(["build"], Map([]))
    |> @hosting.build(morphir_factory(flushes_fail))
    |> @hosting.run(_ => raise BuildFailed)
  assert_eq(failed.exit_code().to_int(), 1)
  assert_eq(flushes_fail.val, 1)

  // Code 2: usage error before start runs 0 flushes.
  let flushes_usage = Ref(0)
  let usage = clean_builder(["--no-such-option"], Map([]))
    |> @hosting.build(morphir_factory(flushes_usage))
    |> @hosting.run(_ => ())
  assert_eq(usage.exit_code().to_int(), 2)
  assert_eq(flushes_usage.val, 0)

  // Code 2: command binding error flushes telemetry once.
  let flushes_bind = Ref(0)
  let bind_err = clean_builder(["build"], Map([]))
    |> @hosting.build(morphir_factory(flushes_bind))
    |> @hosting.run(ctx => {
      let _ : String = @config.bind(ctx.config, "missing.required")
    })
  assert_eq(bind_err.exit_code().to_int(), 2)
  assert_eq(flushes_bind.val, 1)

  // Code 130: Interrupt signal stops command cleanly and flushes telemetry once.
  let flushes_sig = Ref(0)
  let signal : Ref[@hosting.SignalKind?] = Ref(None)
  let sig_outcome = clean_builder(["build"], Map([]))
    |> @hosting.build(morphir_factory(flushes_sig))
    |> @hosting.run(
      ctx => {
        signal.val = Some(Interrupt)
        ctx.check_cancelled()
      },
      signals=@hosting.SignalProbe::new(() => signal.val),
    )
  assert_eq(sig_outcome.exit_code().to_int(), 130)
  assert_true(sig_outcome.stop_reason() is Signal(Interrupt))
  assert_eq(flushes_sig.val, 1)
}
