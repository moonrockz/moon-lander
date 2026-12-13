///|
/// Test zero is also the child body. `run` returns before the factory or hook
/// can write a marker. Without the helper variable it returns at once.
async test "helper for argparse process exit and standard error" {
  guard @env.get_env_var("LANDER_ARGPARSE_HELPER") is Some(mode) else { return }
  let argv = match mode {
    "help" => ["--help"]
    "version" => ["--version"]
    _ => ["--no-such-option"]
  }
  let outcome = @hosting.builder(@lander_core.AppName::parse("acme"), argv)
    |> @hosting_argparse.command(name => {
      @argparse.Command(name, version="1.2.3")
    })
    |> @hosting.service("a", start=_ => println("unexpected hook"))
    |> @hosting.build(_ => println("unexpected factory"))
    |> @hosting.run(_ => println("unexpected command"))
  // `run` returns in all three modes; only the console driver ends the process.
  assert_eq(
    outcome.exit_code().to_int(),
    if mode == "help" || mode == "version" {
      0
    } else {
      2
    },
  )
  println("code=\{outcome.exit_code().to_int()}")
}

///|
#cfg(target="native")
fn test_process() -> (String, Array[String]) raise {
  let args = @env.args()
  guard args.length() > 1 && args[1].split(":").next() is Some(file) else {
    fail("unexpected test arguments")
  }
  (args[0], ["\{file}:0-1"])
}

///|
#cfg(target="native")
async test "help and version return 0 before services and usage errors write argparse text to stderr" {
  let (exe, args) = test_process()
  for
    (mode, text) in [
      ("help", "Usage: acme"),
      ("version", "1.2.3"),
      ("unknown", "--no-such-option"),
    ] {
    let (code, out, err) = @async.with_timeout(10000, () => {
      let result = @process.run(
        exe,
        args,
        extra_env=Map::from_array([("LANDER_ARGPARSE_HELPER", mode)]),
        stdout=Collect,
        stderr=Collect,
        accepted_exit_code=_ => true,
      )
      let err = @test_child.application_stderr(
        result.stderr_text(),
        file="process_wbtest.mbt",
      )
      (result.exit_code, result.stdout_text(), err)
    })
    assert_eq(code, 0, msg=out + err)
    let output = if mode == "unknown" { err } else { out }
    assert_true(output.contains(text), msg=output)
    if mode == "unknown" {
      assert_true(output.contains("acme: error:"), msg=output)
      assert_true(out.contains("code=2"), msg=out)
    } else {
      assert_eq(err, "")
      // The text occurs one time, and `run` returns after it.
      assert_eq(out.split(text).count() - 1, 1, msg=out)
      assert_true(out.contains("code=0"), msg=out)
    }
    assert_false(out.contains("unexpected"), msg=out)
    assert_false(err.contains("unexpected factory"), msg=err)
  }
}
