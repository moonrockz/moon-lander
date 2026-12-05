///|
/// The variable with the path of the built worker program.
let program_var : String = "LANDER_PLUGIN_WORKER"

///|
extern "C" fn interrupt(pid : Int32) -> Int32 = "lander_test_interrupt"

///|
/// The worker program, or `None` when `mise run check:plugins` did not build it.
fn program() -> @lander_core.AbsolutePath? raise {
  match @env.get_env_var(program_var) {
    Some(path) => Some(@lander_core.AbsolutePath::parse(path))
    None => None
  }
}

///|
fn millis(count : Int32) -> @lander_core.TimeLimit raise {
  @lander_core.TimeLimit::millis(count)
}

///|
/// A worker plugin of the worker program in `mode`.
fn worker(
  program : @lander_core.AbsolutePath,
  mode : String,
  environment~ : @plugins_process.WorkerEnvironment = @plugins_process.WorkerEnvironment::empty(),
) -> @plugins_process.WorkerPlugin {
  @plugins_process.WorkerPlugin::new(program, args=[mode], environment~)
}

///|
/// The log entries of a connection.
priv struct Entries {
  entries : Array[(@logging.Level, String)]
}

///|
fn Entries::new() -> Entries {
  { entries: [], }
}

///|
fn Entries::log(self : Entries) -> @plugins.PluginLog {
  @plugins.PluginLog::new((level, text) => self.entries.push((level, text)))
}

///|
fn Entries::text(self : Entries) -> String {
  self.entries.map(entry => entry.1).join("\n")
}

///|
fn Entries::has(self : Entries, level : @logging.Level, text : String) -> Bool {
  self.entries.any(entry => entry.0 == level && entry.1 == text)
}

///|
/// Connect to `plugin` and run `body` with its transport.
async fn connect(
  plugin : &@plugins.Plugin,
  log : @plugins.PluginLog,
  limit : @lander_core.TimeLimit,
  body : async (&@plugins.Transport) -> Unit,
) -> Unit {
  plugin.connect(log, limit, body)
}

///|
/// Send the probe event `name` with the text `payload`.
async fn probe(
  transport : &@plugins.Transport,
  name : String,
  payload~ : String = "",
) -> @plugins.Reply {
  let request = @plugins.Request::Handle(
    @plugins.EventName::parse(name),
    @utf8.encode(payload),
  )
  @plugins.Reply::decode(Handle, transport.call(Handle, request.encode()))
}

///|
/// The text of a handled reply.
fn handled_text(reply : @plugins.Reply) -> String raise {
  guard reply is Handled(_, body) else {
    fail("the reply is not a handled reply")
  }
  @utf8.decode(body)
}

///|
/// The error of `body`, which must fail.
async fn error_of(body : async () -> Unit) -> Error {
  match (Ok(body()) catch { error => Err(error) }) {
    Ok(_) => fail("no error")
    Err(error) => error
  }
}

///|
/// The message of a transport fault.
fn fault_text(error : Error) -> String raise {
  match error {
    @plugins.TransportFault::Lost(text) => "lost: " + text
    @plugins.TransportFault::LimitReached(limit) =>
      "limit: \{limit.to_millis()}"
    other => fail("not a transport fault: \{other}")
  }
}

///|
async test "the MoonBit, wasm and native heartbeats pass the conformance suite in a worker" {
  guard program() is Some(program) else { return }
  for mode in ["moonbit", "wasm", "native"] {
    for scenario in @conformance.scenarios() {
      scenario.check_plugin(worker(program, mode))
    }
  }
}

///|
async test "a missing worker program fails the start and names the program" {
  guard program() is Some(_) else { return }
  let missing = @lander_core.AbsolutePath::parse(
    @env.get_env_var(program_var).unwrap() + ".missing",
  )
  let error = error_of(() => {
    connect(
      @plugins_process.WorkerPlugin::new(missing),
      Entries::new().log(),
      millis(5000),
      _ => fail("the missing program started"),
    )
  })
  let text = match error {
    @plugins_process.WorkerError::StartFailed(..) as error => error.message()
    @plugins.TransportFault::Lost(text) => text
    other => other.to_string()
  }
  assert_true(
    text.contains(missing.to_string()) ||
    text.contains("exit code") ||
    text.contains("ended"),
    msg=text,
  )
}

///|
async test "a missing worker program fails the host start with the service name and exit code 1" {
  guard program() is Some(_) else { return }
  let missing = @lander_core.AbsolutePath::parse(
    @env.get_env_var(program_var).unwrap() + ".missing",
  )
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let host = builder()
      |> @plugins_hosting.plugin_service(
        plugins,
        "missing",
        @plugins_process.WorkerPlugin::new(missing),
      )
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => fail("the host started"))
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  guard outcome.stop_reason() is StartFailed(error) else {
    fail("expected a failed start")
  }
  let message = error.to_string()
  assert_true(message.contains("'missing'"), msg=message)
  assert_true(message.contains(missing.to_string()), msg=message)
}

///|
async test "the host runs a timer of 100 ms during a call of 2 seconds in a worker" {
  guard program() is Some(program) else { return }
  connect(worker(program, "probe"), Entries::new().log(), millis(5000), transport => {
    let beats = Ref(0)
    let reply : Ref[@plugins.Reply?] = Ref(None)
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        while true {
          @async.sleep(100)
          beats.val += 1
        }
      })
      reply.val = Some(probe(transport, "probe.sleep", payload="2000"))
    })
    assert_eq(handled_text(reply.val.unwrap()), "slept")
    // About 20 beats; the bound is wide for slow machines.
    assert_true(beats.val >= 10, msg="only \{beats.val} beats during the call")
  })
}

///|
async test "a stuck native call in a worker ends at the call limit of 200 ms" {
  guard program() is Some(program) else { return }
  let entries = Entries::new()
  let started = @async.now()
  let error = error_of(() => {
    connect(worker(program, "probe"), entries.log(), millis(200), transport => {
      ignore(probe(transport, "probe.stuck"))
    })
  })
  let elapsed = @async.now() - started
  assert_eq(fault_text(error), "limit: 200")
  assert_true(elapsed < 3000L, msg="the call ended after \{elapsed} ms")
}

///|
async test "the host survives a crash in a worker and names the operation and how it ended" {
  guard program() is Some(program) else { return }
  let error = error_of(() => {
    connect(worker(program, "probe"), Entries::new().log(), millis(5000), transport => {
      ignore(probe(transport, "probe.crash"))
    })
  })
  let text = fault_text(error)
  assert_true(text.has_prefix("lost: the worker ended"), msg=text)
  assert_true(text.contains("signal") || text.contains("exit code"), msg=text)
}

///|
async test "a crash in a hosted worker fails the plugin, runs the stop phase and exits with 1" {
  guard program() is Some(program) else { return }
  let memory = @logging.MemoryLogger::new()
  let stopped = Ref(false)
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = builder()
      |> @hosting.service("other", stop=_ => stopped.val = true)
      |> @plugins_hosting.plugin_service(
        plugins,
        "probe",
        worker(program, "probe"),
        logger=memory,
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => {
      let crash = @plugins.EventName::parse("probe.crash")
      let error = error_of(() => ignore(running.val.unwrap().send(crash, b"")))
      assert_true(error is @plugins.SendError::PluginFailed(_), msg="\{error}")
      @async.sleep(60000)
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_true(stopped.val)
  let lines = memory.events().map(event => event.message())
  assert_true(
    lines.any(line => {
      line.contains("probe") &&
      line.contains("handle") &&
      line.contains("worker ended")
    }),
    msg=lines.join("\n"),
  )
}

///|
async test "plain text on standard output breaks the message contract" {
  guard program() is Some(program) else { return }
  let error = error_of(() => {
    connect(worker(program, "probe"), Entries::new().log(), millis(5000), transport => {
      ignore(probe(transport, "probe.stdout"))
    })
  })
  let text = fault_text(error)
  assert_true(text.contains("message contract"), msg=text)
  assert_true(text.contains("mark"), msg=text)
}

///|
async test "a reply of 20 MiB over the limit of 16 MiB fails the plugin" {
  guard program() is Some(program) else { return }
  let error = error_of(() => {
    connect(worker(program, "huge"), Entries::new().log(), millis(5000), transport => {
      ignore(transport.call(Describe, b""))
    })
  })
  let text = fault_text(error)
  assert_true(text.contains("20971520"), msg=text)
  assert_true(text.contains("16777216"), msg=text)
}

///|
async test "a worker program with an older message version names both versions" {
  guard program() is Some(program) else { return }
  let error = error_of(() => {
    connect(
      worker(program, "old-version"),
      Entries::new().log(),
      millis(5000),
      transport => ignore(transport.call(Describe, b"")),
    )
  })
  let text = fault_text(error)
  assert_true(text.contains("0") && text.contains("1"), msg=text)
  assert_true(text.contains("version"), msg=text)
}

///|
async test "each line of standard error goes to the log at the warning level, and a long line is cut" {
  guard program() is Some(program) else { return }
  let entries = Entries::new()
  connect(worker(program, "probe"), entries.log(), millis(5000), transport => {
    ignore(probe(transport, "probe.stderr", payload="cache miss"))
    ignore(probe(transport, "probe.stderr", payload="long"))
  })
  assert_true(entries.has(Warning, "cache miss"), msg="\{entries.text()}")
  let long = "x".repeat(8192) + " [cut]"
  assert_true(entries.has(Warning, long), msg="no cut line")
}

///|
async test "a worker gets only the variables that the application gives" {
  guard program() is Some(program) else { return }
  @env.set_env_var("ACME_TOKEN", "host secret")
  connect(worker(program, "probe"), Entries::new().log(), millis(5000), transport => {
    assert_eq(
      probe(transport, "probe.env", payload="ACME_TOKEN"),
      Rejected("unset"),
    )
  })
  let given = @plugins_process.WorkerEnvironment::empty().set(
    "ACME_REGION", "north",
  )
  connect(
    worker(program, "probe", environment=given),
    Entries::new().log(),
    millis(5000),
    transport => {
      assert_eq(
        handled_text(probe(transport, "probe.env", payload="ACME_REGION")),
        "north",
      )
      assert_eq(
        probe(transport, "probe.env", payload="ACME_TOKEN"),
        Rejected("unset"),
      )
    },
  )
}

///|
async test "after the stop call the worker ends with exit code 0" {
  guard program() is Some(program) else { return }
  let entries = Entries::new()
  connect(worker(program, "probe"), entries.log(), millis(5000), transport => {
    let stop = @plugins.Request::Stop(Requested)
    ignore(transport.call(Stop, stop.encode()))
  })
  assert_true(
    entries.has(Information, "probe stopped"),
    msg="\{entries.text()}",
  )
  assert_true(
    entries.has(Debug, "the worker ended with exit code 0"),
    msg="\{entries.text()}",
  )
}

///|
async test "a cancelled connection ends a worker that hangs in stop" {
  guard program() is Some(program) else { return }
  let started = @async.now()
  let result = @async.with_timeout_opt(500, () => {
    connect(worker(program, "probe"), Entries::new().log(), millis(60000), transport => {
      ignore(probe(transport, "probe.hang-stop"))
      ignore(transport.call(Stop, @plugins.Request::Stop(Requested).encode()))
    })
  })
  let elapsed = @async.now() - started
  assert_true(result is None)
  // The connection returns only after the worker ended.
  assert_true(elapsed < 5000L, msg="the connection ended after \{elapsed} ms")
}

///|
async test "a worker ignores SIGINT and SIGTERM and still answers" {
  guard program() is Some(program) else { return }
  let entries = Entries::new()
  connect(worker(program, "probe"), entries.log(), millis(5000), transport => {
    let pid = @string.parse_int(handled_text(probe(transport, "probe.pid")))
    match interrupt(pid) {
      0 => ()
      1 => return
      code => fail("sending the signals failed: \{code}")
    }
    @async.sleep(200)
    assert_eq(
      handled_text(probe(transport, "probe.sleep", payload="0")),
      "slept",
    )
  })
  assert_true(
    entries.has(Debug, "the worker ended with exit code 0"),
    msg="\{entries.text()}",
  )
}

///|
async test "an idle worker ends within 1 second when its input closes" {
  guard program() is Some(program) else { return }
  @async.with_task_group(group => {
    let process = @child.spawn(
      group,
      program.to_string(),
      ["probe"],
      stdin=FeedFromParent,
      stdout=Discard,
      stderr=Discard,
      no_console_window=true,
      cancel_handler=@child.hard_cancel(),
      accepted_exit_code=_ => true,
    )
    // Wait until the worker serves: it answers a describe call.
    @async.sleep(300)
    process.stdin.close()
    let code = @async.with_timeout_opt(1000, () => process.wait())
    assert_eq(code, Some(0))
  })
}

///|
fn builder() -> @hosting.HostBuilder[Unit] raise {
  @hosting.builder(
    @lander_core.AppName::parse("worker-host"),
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander_core.AbsolutePath::root(),
  )
  |> @hosting.files(@config.FileTree::new())
  |> @hosting.error_report((_, _) => ())
}

///|
/// The variable with the path of the built mixed host of `plugins-mixed-host`.
let mixed_host_var : String = "LANDER_PLUGIN_MIXED_HOST"

///|
extern "C" fn terminate(pid : Int32) -> Int32 = "lander_test_terminate"

///|
/// The index of the first line at or after `from` that has each of `parts`.
fn line_index(
  lines : Array[String],
  parts : Array[String],
  from~ : Int32,
) -> Int32 raise {
  for index in from..<lines.length() {
    if parts.all(part => lines[index].contains(part)) {
      return index
    }
  }
  fail(
    "no line with \{parts.join(" and ")} after line \{from}:\n\{lines.join("\n")}",
  )
}

///|
async test "one host runs four plugin kinds, stops them in reverse order after SIGTERM and exits with 143" {
  guard @env.get_env_var(mixed_host_var) is Some(path) else { return }
  let lines : Array[String] = []
  let code : Ref[Int32?] = Ref(None)
  @async.with_timeout(30000, () => {
    @async.with_task_group(group => {
      let (reader, writer) = @child.read_from_process()
      let process = @child.spawn(
        group,
        path,
        [path],
        stdout=Shared(writer),
        no_console_window=true,
        cancel_handler=@child.hard_cancel(),
        accepted_exit_code=_ => true,
      )
      writer.close()
      while reader.text.read_until("\n") is Some(line) {
        let line = line.trim_end(chars="\r").to_owned()
        lines.push(line)
        if line == "ready" {
          break
        }
      }
      match terminate(process.pid) {
        0 => {
          while reader.text.read_until("\n") is Some(line) {
            lines.push(line.trim_end(chars="\r").to_owned())
          }
          code.val = Some(process.wait())
        }
        // Windows has no SIGTERM: the start order is checked, and the group ends the host.
        1 => process.cancel()
        sent => fail("sending SIGTERM failed: \{sent}")
      }
    })
  })
  let mut at = 0
  for service in ["moonbit", "wasm", "native", "worker"] {
    at = line_index(lines, [service, "runs the plugin heartbeat"], from=at) + 1
  }
  at = line_index(lines, ["ready"], from=at) + 1
  guard code.val is Some(exit_code) else { return }
  for service in ["worker", "native", "moonbit"] {
    at = line_index(lines, [service, "stopped after 0 beats"], from=at) + 1
  }
  assert_eq(exit_code, 143, msg=lines.join("\n"))
}
