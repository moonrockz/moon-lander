///|
/// The scenarios of the `wasm-plugins` specification. The guest modules come from
/// `guests.generated.mbt`, so no test reads a file.

///|
fn heartbeat() -> @plugins_wasm.WasmPlugin {
  @plugins_wasm.WasmPlugin::new(heartbeat_module())
}

///|
fn faults() -> @plugins_wasm.WasmPlugin {
  @plugins_wasm.WasmPlugin::new(faults_module())
}

///|
fn seconds(count : Int32) -> @lander_core.TimeLimit raise {
  @lander_core.TimeLimit::seconds(count)
}

///|
/// Connect to `plugin`, and give the error of the connection. It fails when the
/// body runs, because no guest code may run before such an error.
async fn connect_error(plugin : @plugins_wasm.WasmPlugin) -> Error {
  let mut ran = false
  (plugin : &@plugins.Plugin).connect(
    @plugins.PluginLog::new((_, _) => ()),
    seconds(5),
    _ => ran = true,
  ) catch {
    error => {
      assert_false(ran)
      return error
    }
  }
  fail("the plugin loaded")
}

///|
/// Make one call and decode its reply.
async fn call(
  transport : &@plugins.Transport,
  request : @plugins.Request,
) -> @plugins.Reply {
  let operation = request.operation()
  @plugins.Reply::decode(operation, transport.call(operation, request.encode()))
}

///|
/// Start a new instance of `plugin` and give the reply to the event `event`.
async fn reply(
  plugin : @plugins_wasm.WasmPlugin,
  event : String,
) -> @plugins.Reply {
  let result : Ref[@plugins.Reply?] = Ref(None)
  let request = @plugins.Request::Handle(@plugins.EventName::parse(event), b"")
  (plugin : &@plugins.Plugin).connect(
    @plugins.PluginLog::new((_, _) => ()),
    seconds(5),
    transport => {
      ignore(call(transport, Describe))
      ignore(call(transport, Start(b"")))
      result.val = Some(call(transport, request))
    },
  )
  result.val.unwrap()
}

///|
/// Start a new instance of `plugin` and give the fault of the event `event`.
async fn fault(
  plugin : @plugins_wasm.WasmPlugin,
  event : String,
) -> @plugins.TransportFault {
  ignore(reply(plugin, event)) catch {
    @plugins.TransportFault::Trapped(text) => return Trapped(text)
    @plugins.TransportFault::LimitReached(limit) => return LimitReached(limit)
    @plugins.TransportFault::MemoryLimitReached => return MemoryLimitReached
    @plugins.TransportFault::Denied(function~) => return Denied(function~)
    @plugins.TransportFault::Lost(reason) => return Lost(reason)
    error => raise error
  }
  fail("the plugin replied")
}

///|
async test "the MoonBit guest passes the conformance suite" {
  for scenario in @conformance.scenarios() {
    scenario.check_plugin(heartbeat())
  }
}

///|
test "the MoonBit guest imports only functions of the Extism kernel" {
  let module_ = @engine.Engine::default().compile(heartbeat_module())
  let imports = module_
    .imports()
    .map(import_ => import_.module_ + "." + import_.name)
  imports.sort()
  let kernel = [
    "alloc", "error_set", "input_length", "input_load_u8", "log_debug", "log_error",
    "log_info", "log_trace", "log_warn", "output_set", "store_u8",
  ]
  let expected = kernel.map(name => "extism:host/env." + name)
  expected.sort()
  assert_eq(imports, expected)
}

///|
async test "a module with no export for tick does not load, and no guest code runs" {
  let error = connect_error(
    @plugins_wasm.WasmPlugin::new(missing_export_module()),
  )
  assert_eq(
    error.to_string(),
    "the module does not export the function moonlander_tick",
  )
  guard error is @plugins_wasm.WasmError::MissingExport(name) else {
    fail("another error: \{error}")
  }
  assert_eq(name, "moonlander_tick")
}

///|
test "the start code of the module without tick traps, so the test above sees guest code" {
  let started = try {
    ignore(@extism.Plugin::load(@extism.Manifest::new(missing_export_module())))
    "loaded"
  } catch {
    Engine(Start(Trap(_))) => "trapped"
    _ => "another error"
  }
  assert_eq(started, "trapped")
}

///|
async test "a module that imports an unknown function does not load" {
  let error = connect_error(
    @plugins_wasm.WasmPlugin::new(unknown_import_module()),
  )
  guard error is @plugins_wasm.WasmError::UnknownImport(import_) else {
    fail("another error: \{error}")
  }
  assert_eq(import_, "acme.launch")
}

///|
async test "bytes that are no module do not load" {
  let error = connect_error(@plugins_wasm.WasmPlugin::new(b"not a module"))
  assert_true(error is @plugins_wasm.WasmError::InvalidModule(_))
}

///|
async test "an HTTP request that the application does not permit is denied" {
  let result = fault(faults(), "fault.http")
  assert_eq(result, Denied(function="http_request"))
}

///|
async test "an HTTP request goes to the handler that the application permits" {
  let requests = []
  let plugin = faults().http(request => {
    requests.push(request.method_ + " " + request.url)
    { status: 200, headers: {}, body: b"", }
  })
  assert_eq(reply(plugin, "fault.http"), Handled(Idle, b""))
  assert_eq(requests, ["GET https://example.com/"])
}

///|
async test "a trap ends the call with a fault" {
  assert_eq(fault(faults(), "fault.trap"), Trapped("unreachable code"))
}

///|
async test "a plugin that needs more memory than its limit fails with a memory limit error" {
  let plugin = faults().memory(@plugins_wasm.MemoryLimit::pages(64))
  assert_eq(fault(plugin, "fault.grow"), MemoryLimitReached)
}

///|
async test "a plugin within its memory limit gets its memory" {
  let plugin = faults().memory(@plugins_wasm.MemoryLimit::pages(4096))
  assert_eq(reply(plugin, "fault.grow"), Handled(Idle, b"64"))
}

///|
/// A host with a plugin and two other services.
fn builder() -> @hosting.HostBuilder[Unit] raise {
  @hosting.builder(
    @lander_core.AppName::parse("wasm-plugin-host"),
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander_core.AbsolutePath::root(),
  )
  |> @hosting.files(@config.FileTree::new())
  |> @hosting.error_report((_, _) => ())
}

///|
/// Run a host with `store`, the plugin and `web`. `command` gets the running
/// plugin. The log gets the start and the stop of the two other services.
async fn run_host(
  plugin : @plugins_wasm.WasmPlugin,
  log : Array[String],
  command : async (@plugins_hosting.RunningPlugin) -> Unit,
  call_limit? : @lander_core.TimeLimit,
) -> @hosting.RunOutcome {
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let service = (builder, name : String) => {
      @hosting.service(builder, name, start=_ => log.push("start \{name}"), stop=_ => {
        log.push("stop \{name}")
      })
    }
    let host = builder()
      |> service("store")
      |> @plugins_hosting.plugin_service(
        plugins,
        "faults",
        plugin,
        call_limit?,
        started=plugin => running.val = Some(plugin),
      )
      |> service("web")
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => command(running.val.unwrap()))
  })
}

///|
/// Send the event `event`, and give the error of the send.
async fn send_error(
  plugin : @plugins_hosting.RunningPlugin,
  event : String,
) -> Error {
  ignore(plugin.send(@plugins.EventName::parse(event), b"")) catch {
    error => return error
  }
  fail("the plugin replied")
}

///|
async test "after a memory limit error the host stops with code 1 and runs the stop phase" {
  let log = []
  let sent : Ref[Error?] = Ref(None)
  let outcome = run_host(
    faults().memory(@plugins_wasm.MemoryLimit::pages(64)),
    log,
    plugin => {
      sent.val = Some(send_error(plugin, "fault.grow"))
      @async.sleep(10_000)
    },
  )
  assert_true(
    sent.val
    is Some(
      @plugins.SendError::PluginFailed(
        NoResponse(operation=Some(Handle), fault=MemoryLimitReached),
      ),
    ),
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(log, ["start store", "start web", "stop web", "stop store"])
}

///|
async test "an HTTP handler that refuses a request makes the call fail" {
  let plugin = faults().http(_ => raise @engine.HostError("refused"))
  assert_eq(
    fault(plugin, "fault.http"),
    Trapped("a host function failed: refused"),
  )
}

///|
async test "a denied HTTP request in a host fails the plugin with the name of the function" {
  let log = []
  let sent : Ref[Error?] = Ref(None)
  let outcome = run_host(faults(), log, plugin => {
    sent.val = Some(send_error(plugin, "fault.http"))
    @async.sleep(10_000)
  })
  assert_true(
    sent.val
    is Some(
      @plugins.SendError::PluginFailed(
        NoResponse(
          operation=Some(Handle),
          fault=Denied(function="http_request"),
        ),
      ),
    ),
  )
  assert_eq(outcome.exit_code(), @hosting.ExitCode::failure())
  assert_eq(log, ["start store", "start web", "stop web", "stop store"])
}
