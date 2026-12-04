///|
test "Morphir-shape host verifies exit codes 0, 1, 2, overrides, reserved env, and one flush on wasm and wasm-gc" {
  let tree = morphir_fixture_tree()

  // Code 0: argparse overrides beat file and env var; MORPHIR_LOG_DIR is reserved; one flush.
  let flushes_ok = Ref(0)
  let ok_outcome = morphir_builder(
      ["build", "--log-format", "json", "-vv"],
      env_vars={
        "HOME": "/home/user",
        "MORPHIR_LOG_DIR": "/var/log/morphir",
        "MORPHIR_LOG__FORMAT": "env",
      },
      files=tree,
    )
    |> @hosting.build(morphir_factory(flushes_ok))
    |> @hosting.run_embedded(ctx => {
      assert_true(ctx.args.subcommand is Some(("build", _)))
      assert_eq(ctx.services.log_format, "json")
      assert_eq(ctx.services.verbosity, 2)
      assert_true(ctx.config.get(@config.KeyPath::parse("log_dir")) is None)
      let has_overrides_700 = ctx.services.reports
        .iter()
        .any(r => r.kind == Overrides && r.priority == 700)
      assert_true(has_overrides_700)
    })
  assert_eq(ok_outcome.exit_code().to_int(), 0)
  assert_eq(flushes_ok.val, 1)

  // Code 1: unhandled command failure still flushes telemetry once.
  let flushes_fail = Ref(0)
  let fail_outcome = morphir_builder(
      ["build"],
      env_vars={ "HOME": "/home/user" },
      files=tree,
    )
    |> @hosting.build(morphir_factory(flushes_fail))
    |> @hosting.run_embedded(_ => raise BuildFailed)
  assert_eq(fail_outcome.exit_code().to_int(), 1)
  assert_eq(flushes_fail.val, 1)

  // Code 2 (usage): unknown flag ends before start with 0 flushes.
  let flushes_usage = Ref(0)
  let usage_outcome = morphir_builder(
      ["--no-such-flag"],
      env_vars={ "HOME": "/home/user" },
      files=tree,
    )
    |> @hosting.build(morphir_factory(flushes_usage))
    |> @hosting.run_embedded(_ => ())
  assert_eq(usage_outcome.exit_code().to_int(), 2)
  assert_eq(flushes_usage.val, 0)

  // Code 2 (config): invalid --environment ends before start with 0 flushes.
  let flushes_bad_env = Ref(0)
  let bad_env_outcome = morphir_builder(
      ["build", "--environment", "../bad"],
      env_vars={ "HOME": "/home/user" },
      files=tree,
    )
    |> @hosting.build(morphir_factory(flushes_bad_env))
    |> @hosting.run_embedded(_ => ())
  assert_eq(bad_env_outcome.exit_code().to_int(), 2)
  assert_eq(flushes_bad_env.val, 0)

  // Code 2 (command binding error): started telemetry still flushes once.
  let flushes_bind = Ref(0)
  let bind_outcome = morphir_builder(
      ["build"],
      env_vars={ "HOME": "/home/user" },
      files=tree,
    )
    |> @hosting.build(morphir_factory(flushes_bind))
    |> @hosting.run_embedded(ctx => {
      let _ : String = @config.bind(ctx.config, "missing.required")
    })
  assert_eq(bind_outcome.exit_code().to_int(), 2)
  assert_eq(flushes_bind.val, 1)
}
