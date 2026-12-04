///|
/// Child helper for testing `@lander.run` driver selection on native (Task 16.4).
/// Without `LANDER_DRIVER_CHILD` set, returns immediately.
test "helper for native @lander.run console driver selection" {
  guard @env.get_env_var("LANDER_DRIVER_CHILD") is Some(mode) else { return }
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander.AbsolutePath::root(),
  )
  |> @lander.service(
    "a",
    start=_ => @stdio.stdout.text.write("hook=a.start\n"),
    stop=_ => @stdio.stdout.text.write("hook=a.stop\n"),
  )
  |> @lander.run(_ => {
    @stdio.stdout.text.write("ready\n")
    if mode == "signal" {
      @async.sleep(30_000)
    }
  })
}

///|
fn is_windows() -> Bool {
  @env.get_env_var("OS") == Some("Windows_NT")
}

///|
fn self_test_process() -> (String, Array[String]) raise {
  let args = @env.args()
  guard args.length() > 1 && args[1].split(":").next() is Some(file) else {
    fail("unexpected test arguments")
  }
  (args[0], ["\{file}:0-1"])
}

///|
async test "native @lander.run selects the console driver and stops gracefully on SIGINT" {
  let (exe, args) = self_test_process()
  // Clean exit 0 path runs on every OS (including Windows).
  let clean = @async.with_timeout(15_000, () => {
    @process.run(
      exe,
      args,
      extra_env=Map::from_array([("LANDER_DRIVER_CHILD", "clean")]),
      stdout=Collect,
      stderr=Collect,
      accepted_exit_code=_ => true,
    )
  })
  assert_eq(clean.exit_code, 0, msg=clean.stdout_text() + clean.stderr_text())
  assert_true(clean.stdout_text().contains("hook=a.start"))
  assert_true(clean.stdout_text().contains("hook=a.stop"))

  if is_windows() {
    return
  }
  // POSIX SIGINT path: console driver catches SIGINT, runs stop hooks, exits 130.
  let lines : Array[String] = []
  let mut code = -1
  @async.with_timeout(15_000, () => {
    @async.with_task_group(group => {
      let (reader, writer) = @process.read_from_process()
      defer reader.close()
      let child = @process.spawn(
        group,
        exe,
        args,
        extra_env=Map::from_array([("LANDER_DRIVER_CHILD", "signal")]),
        stdout=Shared(writer),
        cancel_handler=@process.hard_cancel(),
      )
      writer.close()
      while reader.text.read_until("\n") is Some(line) {
        let trimmed = line.trim_end(chars="\r").to_owned()
        lines.push(trimmed)
        if trimmed == "ready" {
          let kill_result = @process.run("kill", ["-INT", child.pid.to_string()])
          assert_eq(kill_result.exit_code, 0)
        }
      }
      code = child.wait()
    })
  })
  assert_eq(code, 130, msg=lines.join("\n"))
  assert_true(lines.contains("hook=a.start"), msg=lines.join("\n"))
  assert_true(lines.contains("hook=a.stop"), msg=lines.join("\n"))
}
