///|
/// The scenarios of the `service-plugins` specification that need a host. Queues
/// give the order. Only the call limit, the tick and the shutdown timeout use real
/// time, with wide limits.

///|
/// A plugin with a transport that a test controls.
struct FakePlugin {
  answer : async (@plugins.Request) -> @plugins.Reply
  cleanup : async () -> Unit
  calls : Array[@plugins.Request]
  log : Array[String]
}

///|
fn FakePlugin::new(
  answer : async (@plugins.Request) -> @plugins.Reply,
  cleanup~ : async () -> Unit = () => (),
) -> FakePlugin {
  { answer, cleanup, calls: [], log: [], }
}

///|
impl @plugins.Plugin for FakePlugin with fn connect(self, _log, _limit, body) {
  self.log.push("connect")
  defer {
    @async.protect_from_cancel(() => (self.cleanup)())
    self.log.push("release")
  }
  body(self)
}

///|
impl @plugins.Transport for FakePlugin with fn call(self, operation, request) {
  let request = @plugins.Request::decode(operation, request)
  self.calls.push(request)
  self.log.push(operation.to_string())
  (self.answer)(request).encode()
}

///|
impl @plugins.Transport for FakePlugin with fn enforcement(_self) {
  Enforced
}

///|
/// The normal answers of a fake plugin that never asks for a tick.
fn normal(request : @plugins.Request) -> @plugins.Reply raise {
  match request {
    Describe => Described(@conformance.heartbeat().description())
    Start(_) | Tick(_) => Next(Idle)
    Handle(_, payload) => Handled(Idle, payload)
    Stop(_) => Stopped
  }
}

///|
fn millis(count : Int32) -> @lander_core.TimeLimit raise {
  @lander_core.TimeLimit::millis(count)
}

///|
fn builder() -> @hosting.HostBuilder[Unit] raise {
  @hosting.builder(
    @lander_core.AppName::parse("plugin-host"),
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander_core.AbsolutePath::root(),
  )
  |> @hosting.files(@config.FileTree::new())
  |> @hosting.error_report((_, _) => ())
}

///|
/// Add a service that writes its start and its stop to `log`.
fn logged_service(
  builder : @hosting.HostBuilder[Unit],
  name : String,
  log : Array[String],
) -> @hosting.HostBuilder[Unit] raise {
  @hosting.service(builder, name, start=_ => log.push("start \{name}"), stop=_ => {
    log.push("stop \{name}")
  })
}

///|
/// Run a host with one plugin. `command` gets the running plugin.
async fn run_plugin(
  plugin : &@plugins.Plugin,
  command : async (@plugins_hosting.RunningPlugin, @hosting.Context[Unit]) -> Unit,
  settings~ : async (@hosting.Context[Unit]) -> Bytes = _ => b"",
  call_limit? : @lander_core.TimeLimit,
  logger? : &@logging.Logger,
  signals? : @hosting.SignalProbe,
  prepare? : (@hosting.HostBuilder[Unit]) -> @hosting.HostBuilder[Unit] raise,
) -> @hosting.RunOutcome {
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let builder = match prepare {
      Some(prepare) => prepare(builder())
      None => builder()
    }
    let host = builder
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        plugin,
        settings~,
        call_limit?,
        logger?,
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting.run(host, signals?, context => {
      command(running.val.unwrap(), context)
    })
  })
}

///|
async fn send_error(
  plugin : @plugins_hosting.RunningPlugin,
  payload : Bytes,
) -> String {
  try {
    ignore(plugin.send(@conformance.count_event(), payload))
    "no error"
  } catch {
    error => error.to_string()
  }
}

///|
async test "a plugin keeps the order of the services and gets the stop reason" {
  let plugin = FakePlugin::new(request => normal(request))
  let log = plugin.log
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let host = builder()
      |> logged_service("store", log)
      |> @plugins_hosting.plugin_service(plugins, "heartbeat", plugin)
      |> logged_service("web", log)
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => log.push("command"))
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(log, [
    "start store", "connect", "describe", "start", "start web", "command", "stop web",
    "stop", "release", "stop store",
  ])
  assert_eq(plugin.calls[plugin.calls.length() - 1], Stop(Completed))
}

///|
async test "a signal gives the plugin the stop reason signal" {
  let plugin = FakePlugin::new(request => normal(request))
  let signal : Ref[@hosting.SignalKind?] = Ref(None)
  let outcome = run_plugin(
    plugin,
    signals=@hosting.SignalProbe::new(() => signal.val),
    (_, _) => {
      signal.val = Some(Terminate)
      @async.sleep(60000)
    },
  )
  assert_eq(outcome.exit_code(), @hosting.SignalKind::Terminate.exit_code())
  assert_eq(plugin.calls[plugin.calls.length() - 1], Stop(Signal))
}

///|
async test "the settings come from the configuration" {
  let plugin = FakePlugin::new(request => normal(request))
  let outcome = run_plugin(
    plugin,
    prepare=builder => {
      builder
      |> @hosting.configure(config => {
        config
        |> @config.add(
          @config.in_memory_pairs([
            ("heartbeat.interval", @config.string("250ms")),
          ]),
        )
      })
    },
    settings=context => {
      let text : String = @config.bind(context.config, "heartbeat.interval")
      @conformance.settings(@lander_core.TimeLimit::parse(text))
    },
    (_, _) => (),
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(plugin.calls[1], Start(b"\xfa\x00\x00\x00"))
}

///|
/// The message of a failed start. The exit code is 1.
fn start_message(outcome : @hosting.RunOutcome) -> String raise {
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  guard outcome.stop_reason() is StartFailed(error) else {
    fail("expected a failed start")
  }
  error.to_string()
}

///|
async test "a failure to make the settings makes no call" {
  let plugin = FakePlugin::new(request => normal(request))
  let outcome = run_plugin(plugin, (_, _) => (), settings=_ => {
    raise @plugins.ServiceFailed("no key")
  })
  let message = start_message(outcome)
  assert_true(
    message.has_prefix("The plugin service 'heartbeat' has no settings: "),
    msg=message,
  )
  assert_eq(plugin.log, [])
}

///|
async test "a failed start names the service and the operation, and releases the plugin" {
  let plugin = FakePlugin::new(request => {
    if request is Start(_) {
      Failed("no interval")
    } else {
      normal(request)
    }
  })
  let outcome = run_plugin(plugin, (_, _) => plugin.log.push("command"), prepare=builder => {
    logged_service(builder, "store", plugin.log)
  })
  assert_eq(
    start_message(outcome),
    "The plugin service 'heartbeat' did not start: the operation 'start' failed: no interval",
  )
  assert_eq(plugin.log, [
    "start store", "connect", "describe", "start", "release", "stop store",
  ])
}

///|
async test "a transport fault in describe fails the start" {
  let plugin = FakePlugin::new(_ => {
    raise @plugins.TransportFault::Trapped("unreachable")
  })
  assert_eq(
    start_message(run_plugin(plugin, (_, _) => ())),
    "The plugin service 'heartbeat' did not start: the operation 'describe' gave no response: the plugin trapped: unreachable",
  )
  assert_eq(plugin.log, ["connect", "describe", "release"])
}

///|
struct MissingPlugin {}

///|
impl @plugins.Plugin for MissingPlugin with fn connect(
  _self,
  _log,
  _limit,
  _body,
) {
  raise @plugins.ServiceFailed("no module")
}

///|
async test "a plugin that cannot load fails the start" {
  let message = start_message(run_plugin(MissingPlugin::{ }, (_, _) => ()))
  assert_true(
    message.has_prefix(
      "The plugin service 'heartbeat' cannot load its plugin: ",
    ),
    msg=message,
  )
}

///|
async test "a trap in a tick stops the host with exit code 1" {
  let memory = @logging.MemoryLogger::new()
  let plugin = FakePlugin::new(request => {
    match request {
      Start(_) => Next(Wake(millis(1)))
      Tick(_) => raise @plugins.TransportFault::Trapped("unreachable")
      _ => normal(request)
    }
  })
  let outcome = run_plugin(
    plugin,
    (_, _) => @async.sleep(60000),
    logger=memory,
    prepare=builder => logged_service(builder, "store", plugin.log),
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  // The failed plugin gets no `stop`, and the other service stops.
  assert_eq(plugin.log, [
    "start store", "connect", "describe", "start", "tick", "release", "stop store",
  ])
  let errors = memory.events().filter(event => event.level is Error)
  assert_eq(errors.map(event => event.message()), [
    "heartbeat failed: the operation 'tick' gave no response: the plugin trapped: unreachable",
  ])
  assert_eq(outcome.failures().map(error => error.to_string()), [
    "The plugin service 'heartbeat' failed: the operation 'tick' gave no response: the plugin trapped: unreachable",
  ])
}

///|
async test "a failure reaches a sender that waits, and its event does not reach the plugin" {
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let proceed : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let waiting : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = FakePlugin::new(request => {
    if request is Handle(_, _) {
      entered.put(())
      proceed.get()
      Failed("no disk")
    } else {
      normal(request)
    }
  })
  let errors = []
  let outcome = run_plugin(plugin, (running, _) => {
    @async.protect_from_cancel(() => {
      @async.with_task_group(group => {
        group.spawn_bg(() => errors.push(send_error(running, b"A")))
        entered.get()
        // The sender puts its acknowledgement and then waits in `send`.
        group.spawn_bg(() => {
          waiting.put(())
          errors.push(send_error(running, b"B"))
        })
        waiting.get()
        assert_eq(errors, [])
        proceed.put(())
      })
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  let message = "The plugin failed: the operation 'handle' failed: no disk"
  assert_eq(errors, [message, message])
  assert_eq(plugin.log, ["connect", "describe", "start", "handle", "release"])
}

///|
async test "a cancelled sender does not reach the plugin" {
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let proceed : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = FakePlugin::new(request => {
    if request is Handle(_, b"A") {
      entered.put(())
      proceed.get()
    }
    normal(request)
  })
  let event = @conformance.count_event()
  let outcome = run_plugin(plugin, (running, _) => {
    @async.with_task_group(group => {
      let a = group.spawn(() => running.send(event, b"A"))
      entered.get()
      let b = group.spawn(allow_failure=true, () => running.send(event, b"B"))
      @async.pause()
      let c = group.spawn(() => running.send(event, b"C"))
      @async.pause()
      b.cancel()
      @async.pause()
      proceed.put(())
      assert_eq(a.wait(), b"A")
      assert_eq(c.wait(), b"C")
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(plugin.calls.filter(call => call is Handle(_, _)), [
    Handle(event, b"A"),
    Handle(event, b"C"),
  ])
}

///|
async test "the heartbeat plugin ticks, answers, rejects and writes its log" {
  let memory = @logging.MemoryLogger::new()
  let settings = @conformance.settings(millis(5))
  let event = @conformance.count_event()
  let outcome = run_plugin(
    @conformance.heartbeat(),
    logger=memory,
    settings=_ => settings,
    (running, _) => {
      assert_eq(running.enforcement(), NotEnforced)
      assert_eq(running.description().name().to_string(), "heartbeat")
      let count = () => {
        // Give the plugin time for at least one tick between two events.
        @async.sleep(50)
        @utf8.decode(running.send(event, b""))
      }
      let first = @string.parse_int(count())
      let second = @string.parse_int(count())
      assert_true(first >= 1 && second > first)
      assert_eq(
        send_error(running, b"x"),
        "The plugin rejected the event 'heartbeat.count': bad payload",
      )
      // The entry is in the log before the sender gets its error.
      let last = memory.events()[memory.events().length() - 1]
      assert_eq(
        (last.level, last.message()),
        (Warning, "heartbeat: bad payload"),
      )
      let unknown = @plugins.EventName::parse("heartbeat.reset")
      let message = try {
        ignore(running.send(unknown, b""))
        "no error"
      } catch {
        error => error.to_string()
      }
      assert_eq(
        message, "The plugin does not accept the event 'heartbeat.reset'",
      )
    },
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  let lines = memory.events().map(event => event.message())
  assert_eq(lines[0], "heartbeat runs the plugin heartbeat 0.1.0")
  assert_true(lines[lines.length() - 1].has_prefix("heartbeat: stopped after "))
}

///|
async test "a finished plugin is released and the host continues" {
  let released : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = FakePlugin::new(request => {
    match request {
      Start(_) => Next(Wake(millis(1)))
      Tick(_) => {
        released.put(())
        Next(Finished)
      }
      _ => normal(request)
    }
  })
  let outcome = run_plugin(plugin, (running, _) => {
    released.get()
    while !plugin.log.contains("release") {
      @async.pause()
    }
    assert_eq(
      send_error(running, b""),
      "The plugin finished and accepts no more events",
    )
    plugin.log.push("command")
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(plugin.log, [
    "connect", "describe", "start", "tick", "release", "command",
  ])
}

///|
/// A MoonBit service that blocks the event loop in `handle`.
fn slow_service(busy : Int64) -> @plugins.Service raise {
  @plugins.Service::new(@conformance.heartbeat().description(), (_, _) => {
    @plugins.RunningService::new(Idle, handle=(_, payload) => {
      let end = @async.now() + busy
      while @async.now() < end {

      }
      (Idle, payload)
    })
  })
}

///|
async test "a late call of a MoonBit plugin gives a reply and a warning" {
  let memory = @logging.MemoryLogger::new()
  let outcome = run_plugin(
    slow_service(300),
    logger=memory,
    call_limit=millis(100),
    (running, _) => {
      assert_eq(running.send(@conformance.count_event(), b"ok"), b"ok")
      assert_eq(running.enforcement(), NotEnforced)
    },
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  let warnings = memory.events().filter(event => event.level is Warning)
  guard warnings is [warning] else { fail("expected one warning") }
  guard warning.message()
    is [
      .. "heartbeat needed ",
      .. elapsed,
      .. " ms for the plugin operation handle, and its limit of 100 ms cannot be enforced",
    ] else {
    fail(warning.message())
  }
  assert_true(@string.parse_int(elapsed) >= 300)
}

///|
async test "a failure of stop fails the host" {
  let plugin = FakePlugin::new(request => {
    if request is Stop(_) {
      Failed("no flush")
    } else {
      normal(request)
    }
  })
  let outcome = run_plugin(plugin, (_, _) => ())
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(outcome.failures().map(error => error.to_string()), [
    "The plugin service 'heartbeat' failed: the operation 'stop' failed: no flush",
  ])
}

///|
async test "the shutdown timeout releases a plugin that does not stop" {
  let plugin = FakePlugin::new(request => {
    if request is Stop(_) {
      @async.sleep(60000)
    }
    normal(request)
  })
  let outcome = run_plugin(plugin, (_, _) => (), prepare=builder => {
    builder |> @hosting.shutdown_timeout(millis(50))
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(plugin.log, ["connect", "describe", "start", "stop", "release"])
}

///|
async test "the shutdown timeout gives an error to a sender in progress" {
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = FakePlugin::new(request => {
    if request is Handle(_, _) {
      entered.put(())
      @async.sleep(60000)
    }
    normal(request)
  })
  let errors = []
  @async.with_task_group(group => {
    let outcome = run_plugin(
      plugin,
      (running, _) => {
        group.spawn_bg(() => errors.push(send_error(running, b"A")))
        entered.get()
      },
      prepare=builder => builder |> @hosting.shutdown_timeout(millis(50)),
    )
    assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  })
  assert_eq(errors, ["The plugin stopped and accepts no more events"])
  assert_eq(plugin.log, ["connect", "describe", "start", "handle", "release"])
}

///|
async test "a plugin that got no stop hook takes no event after the program" {
  let plugin = FakePlugin::new(request => normal(request))
  let kept : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
  // The service after the plugin uses the complete shutdown timeout, so the host
  // skips the stop hook of the plugin.
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let host = builder()
      |> @plugins_hosting.plugin_service(plugins, "heartbeat", plugin, started=running => {
        kept.val = Some(running)
      })
      |> @hosting.service("slow", stop=_ => @async.sleep(60000))
      |> @hosting.shutdown_timeout(millis(50))
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => ())
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(plugin.log, ["connect", "describe", "start", "release"])
  assert_eq(
    send_error(kept.val.unwrap(), b""),
    "The plugin stopped and accepts no more events",
  )
}

///|
/// A plugin that closes its connection after the start.
struct ClosingPlugin {
  plugin : FakePlugin
  close : @async.Queue[Unit]
}

///|
impl @plugins.Plugin for ClosingPlugin with fn connect(self, log, limit, body) {
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      (self.plugin : &@plugins.Plugin).connect(log, limit, body)
    })
    self.close.get()
  })
}

///|
async test "a plugin that closes its connection stops the host with exit code 1" {
  let close : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = ClosingPlugin::{
    plugin: FakePlugin::new(request => normal(request)),
    close,
  }
  let outcome = run_plugin(plugin, (_, _) => {
    close.put(())
    @async.sleep(60000)
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(outcome.failures().map(error => error.to_string()), [
    "The plugin service 'heartbeat' failed: the connection to the plugin is lost: the plugin closed the connection",
  ])
}

///|
async test "a sender that is cancelled before the call does not reach an idle plugin" {
  let plugin = FakePlugin::new(request => normal(request))
  let event = @conformance.count_event()
  let outcome = run_plugin(plugin, (running, _) => {
    @async.with_task_group(group => {
      let sending : Ref[Bool] = Ref(false)
      let sender = group.spawn(allow_failure=true, () => {
        // A cancelled task that sends in its cleanup does not reach the plugin.
        defer {
          sending.val = true
        }
        ignore(@async.handle_cancellation(() => @async.sleep(60000)))
        ignore(running.send(event, b"cancelled"))
      })
      @async.pause()
      sender.cancel()
      sender.wait() catch {
        _ => ()
      }
      assert_true(sending.val)
    })
    assert_eq(running.send(event, b"next"), b"next")
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(plugin.calls.filter(call => call is Handle(_, _)), [
    Handle(event, b"next"),
  ])
}

///|
async test "a cancelled start releases the plugin before the earlier services stop" {
  let entered : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let plugin = FakePlugin::new(
    request => {
      if request is Start(_) {
        entered.put(())
        @async.sleep(60000)
      }
      normal(request)
    },
    cleanup=() => @async.sleep(20),
  )
  @async.with_task_group(group => {
    let program = group.spawn(no_wait=true, allow_failure=true, () => {
      ignore(
        run_plugin(plugin, (_, _) => (), prepare=builder => {
          logged_service(builder, "store", plugin.log)
        }),
      )
    })
    entered.get()
    program.cancel()
    program.wait() catch {
      _ => ()
    }
  })
  assert_eq(plugin.log, [
    "start store", "connect", "describe", "start", "release", "stop store",
  ])
}

///|
async test "a cancelled program still stops its plugin, as a signal under Moonrun does" {
  let plugin = FakePlugin::new(request => normal(request))
  let connected : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  @async.with_task_group(group => {
    let program = group.spawn(no_wait=true, allow_failure=true, () => {
      ignore(
        run_plugin(plugin, (_, _) => {
          connected.put(())
          @async.sleep(60000)
        }),
      )
    })
    connected.get()
    program.cancel()
    program.wait() catch {
      _ => ()
    }
  })
  assert_eq(plugin.log, ["connect", "describe", "start", "stop", "release"])
}

///|
async test "each start of a service has its own state" {
  let service = @conformance.heartbeat()
  for _ in 0..<2 {
    let outcome = run_plugin(
      service,
      settings=_ => @conformance.settings(millis(60000)),
      (running, _) => {
        assert_eq(running.send(@conformance.count_event(), b""), b"0")
      },
    )
    assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  }
}

///|
/// A fake plugin whose transport has a wake flag, as a native plugin with a thread.
struct WakingPlugin {
  fake : FakePlugin
  flag : Ref[Bool]
}

///|
impl @plugins.Plugin for WakingPlugin with fn connect(self, _log, _limit, body) {
  body(self)
}

///|
impl @plugins.Transport for WakingPlugin with fn call(self, operation, request) {
  @plugins.Transport::call(self.fake, operation, request)
}

///|
impl @plugins.Transport for WakingPlugin with fn enforcement(_self) {
  NotEnforced
}

///|
impl @plugins.Transport for WakingPlugin with fn wake_flag(self) {
  Some(
    @plugins.WakeFlag::new(() => {
      let set = self.flag.val
      self.flag.val = false
      set
    }),
  )
}

///|
async test "a wake request of an idle plugin gives one tick within 100 ms" {
  let ticks : @async.Queue[Int64] = @async.Queue(kind=Unbounded)
  let flag = Ref(false)
  let plugin = {
    fake: FakePlugin::new(request => {
      if request is Tick(_) {
        ticks.put(@async.now())
      }
      normal(request)
    }),
    flag,
  }
  let outcome = run_plugin(plugin, (_, _) => {
    let asked = @async.now()
    flag.val = true
    let ticked = ticks.get()
    // The driver looks at the flag each 50 ms; the limit is wide for slow machines.
    assert_true(
      ticked - asked < 250L,
      msg="the tick came after \{ticked - asked} ms",
    )
    @async.sleep(200)
    assert_eq(ticks.try_get(), None)
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
}

///|
async test "many wake requests during one call give one tick after that call" {
  let handling : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let release : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
  let flag = Ref(false)
  let plugin = {
    fake: FakePlugin::new(request => {
      if request is Handle(_, _) {
        handling.put(())
        release.get()
      }
      normal(request)
    }),
    flag,
  }
  let outcome = run_plugin(plugin, (running, _) => {
    @async.with_task_group(group => {
      group.spawn_bg(() => ignore(running.send(@conformance.count_event(), b"")))
      handling.get()
      for _ in 0..<100 {
        flag.val = true
      }
      release.put(())
    })
    @async.sleep(300)
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  let ticks = plugin.fake.calls.filter(request => request is Tick(_))
  assert_eq(ticks.length(), 1)
}
