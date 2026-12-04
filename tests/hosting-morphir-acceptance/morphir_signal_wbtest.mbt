///|
/// Child helper for real OS SIGINT testing of the Morphir-shape host on native.
async test "helper for native Morphir-shape SIGINT acceptance" {
  guard @env.get_env_var("LANDER_MORPHIR_CHILD") is Some(_) else { return }
  let flushes = Ref(0)
  let host = morphir_builder(
      ["build", "--log-format", "json"],
      env_vars={ "MORPHIR_LOG_DIR": "/var/log/morphir" },
      working_dir=@lander_core.AbsolutePath::root(),
    )
    |> @hosting.conventions(c => {
      c
      |> @conventions.without(SystemDir)
      |> @conventions.without(UserConfigDir)
      |> @conventions.without(AppHome)
      |> @conventions.boundary("/")
    })
    |> @hosting.build(morphir_factory(flushes))
  @hosting_console.run(
    host,
    _ => {
      @stdio.stdout.text.write("ready\n")
      @async.sleep(30_000)
    },
    completed=(_, _) => @stdio.stdout.text.write("flushes=\{flushes.val}\n"),
  )
}

///|
fn is_windows() -> Bool {
  @env.get_env_var("OS") == Some("Windows_NT")
}

///|
fn morphir_self_process() -> (String, Array[String]) raise {
  let args = @env.args()
  guard args.length() > 1 && args[1].split(":").next() is Some(file) else {
    fail("unexpected test arguments")
  }
  (args[0], ["\{file}:0-1"])
}

///|
async test "native Morphir-shape host handles real SIGINT with exit code 130 and one telemetry flush" {
  if is_windows() {
    return
  }
  let (exe, args) = morphir_self_process()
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
        extra_env=Map::from_array([("LANDER_MORPHIR_CHILD", "1")]),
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
  assert_true(lines.contains("flushes=1"), msg=lines.join("\n"))
}
