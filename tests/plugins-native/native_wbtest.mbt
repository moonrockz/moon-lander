///|
/// The scenarios of the `native-plugin-abi` specification with the C fixture plugins of
/// `fixtures.c`.

///|
extern "C" fn acme_heartbeat() -> @plugins_abi.ServiceTable = "acme_heartbeat"

///|
extern "C" fn acme_audit() -> @plugins_abi.ServiceTable = "acme_audit"

///|
extern "C" fn fixture_with_version(
  version : UInt32,
) -> @plugins_abi.ServiceTable = "fixture_with_version"

///|
extern "C" fn fixture_with_size(size : UInt32) -> @plugins_abi.ServiceTable = "fixture_with_size"

///|
extern "C" fn fixture_without(index : Int32) -> @plugins_abi.ServiceTable = "fixture_without"

///|
extern "C" fn fixture_null_table() -> @plugins_abi.ServiceTable = "fixture_null_table"

///|
extern "C" fn fixture_larger_table() -> @plugins_abi.ServiceTable = "fixture_larger_table"

///|
extern "C" fn fixture_failing_create() -> @plugins_abi.ServiceTable = "fixture_failing_create"

///|
extern "C" fn fixture_waker() -> @plugins_abi.ServiceTable = "fixture_waker"

///|
extern "C" fn fixture_bytes() -> @plugins_abi.ServiceTable = "fixture_bytes"

///|
extern "C" fn fixture_function_calls() -> Int32 = "fixture_function_calls"

///|
extern "C" fn fixture_failing_destroys() -> Int32 = "fixture_failing_destroys"

///|
extern "C" fn fixture_resident_bytes() -> Int64 = "fixture_resident_bytes"

///|
extern "C" fn fixture_page_size() -> Int64 = "fixture_page_size"

///|
/// The resident memory of the process in bytes. Linux gives it in `/proc/self/statm` as
/// the second number, in pages.
async fn resident_bytes() -> Int64 {
  if @fs.exists("/proc/self/statm") {
    let fields = @fs.read_text("/proc/self/statm").split(" ").collect()
    let pages = @string.parse_int64(fields[1]) catch { _ => -1L }
    pages * fixture_page_size()
  } else {
    fixture_resident_bytes()
  }
}

///|
fn seconds(count : Int32) -> @lander_core.TimeLimit raise {
  @lander_core.TimeLimit::seconds(count)
}

///|
/// The error of a load, and the number of service functions that ran during it.
fn load_error(
  table : @plugins_abi.ServiceTable,
) -> (@plugins_abi.NativePluginError, Int32) raise {
  let before = fixture_function_calls()
  match (Ok(@plugins_abi.NativePlugin::load(table)) catch { e => Err(e) }) {
    Ok(_) => fail("the table loaded")
    Err(error) => (error, fixture_function_calls() - before)
  }
}

///|
/// Connect to `plugin` and run `body` with its transport.
async fn with_transport(
  plugin : @plugins_abi.NativePlugin,
  body : async (&@plugins.Transport) -> Unit,
) -> Unit {
  (plugin : &@plugins.Plugin).connect(
    @plugins.PluginLog::new((_, _) => ()),
    seconds(5),
    body,
  )
}

///|
/// The request bytes of the event `event` with an empty payload.
fn event(name : String, payload~ : Bytes = b"") -> Bytes raise {
  @plugins.Request::Handle(@plugins.EventName::parse(name), payload).encode()
}

///|
async test "the C heartbeat passes the conformance suite" {
  let plugin = @plugins_abi.NativePlugin::load(acme_heartbeat())
  for scenario in @conformance.scenarios() {
    scenario.check_plugin(plugin)
  }
}

///|
async test "a larger version 1 table runs with the fields that the host knows" {
  let plugin = @plugins_abi.NativePlugin::load(fixture_larger_table())
  for scenario in @conformance.scenarios() {
    scenario.check_plugin(plugin)
  }
}

///|
test "a table of another ABI version does not load, and no service function runs" {
  for version in [0U, 2U] {
    let (error, calls) = load_error(fixture_with_version(version))
    assert_eq(calls, 0)
    assert_true(
      error is UnsupportedVersion(found=v, supported=1) && v == version,
      msg=error.message(),
    )
  }
  let (error, _) = load_error(fixture_with_version(2))
  assert_eq(
    error.message(),
    "the service table has ABI version 2, and the host supports version 1",
  )
}

///|
test "a table of 63 bytes does not load, and a table of 64 bytes loads" {
  for size in [0U, 32U, 63U] {
    let (error, calls) = load_error(fixture_with_size(size))
    assert_eq(calls, 0)
    assert_true(
      error is TableTooSmall(size=s, minimum=64) && s == size,
      msg=error.message(),
    )
  }
  ignore(@plugins_abi.NativePlugin::load(fixture_with_size(64)))
}

///|
test "a table with no function does not load, and the error names that function" {
  let names = [
    "create", "describe", "start", "handle", "tick", "stop", "destroy",
  ]
  for index, name in names {
    let (error, calls) = load_error(fixture_without(index))
    assert_eq(calls, 0)
    assert_true(error is MissingFunction(_), msg=error.message())
    assert_eq(error.message(), "the service table has no function \{name}")
  }
}

///|
test "an entry function that gives no table does not load" {
  let (error, _) = load_error(fixture_null_table())
  assert_true(error is NullTable, msg=error.message())
}

///|
async test "a failed create fails the connection with its log entries, and destroy does not run" {
  let plugin = @plugins_abi.NativePlugin::load(fixture_failing_create())
  let destroys = fixture_failing_destroys()
  let entries : Array[(@logging.Level, String)] = []
  let mut ran = false
  let error = try {
    (plugin : &@plugins.Plugin).connect(
      @plugins.PluginLog::new((level, text) => entries.push((level, text))),
      seconds(5),
      _ => ran = true,
    )
    fail("the plugin connected")
  } catch {
    error => error
  }
  assert_false(ran)
  guard error is @plugins_abi.NativePluginError::CreateFailed(status~) else {
    fail("unexpected error \{error}")
  }
  assert_eq(status, 7)
  assert_eq(entries, [(Error, "settings file missing")])
  assert_eq(fixture_failing_destroys(), destroys)
}

///|
async test "a call after the release fails, and runs no plugin code" {
  let saved : Ref[&@plugins.Transport?] = Ref(None)
  with_transport(@plugins_abi.NativePlugin::load(acme_heartbeat()), transport => {
    saved.val = Some(transport)
  })
  let reason = try {
    ignore(saved.val.unwrap().call(Describe, b""))
    fail("the released plugin answered")
  } catch {
    @plugins.TransportFault::Lost(reason) => reason
    error => fail("unexpected error \{error}")
  }
  assert_eq(
    reason, "the plugin was released, and the host cannot call it again",
  )
}

///|
async test "a response with length 0 and no data is an empty response" {
  with_transport(@plugins_abi.NativePlugin::load(fixture_bytes()), transport => {
    assert_eq(transport.call(Handle, event("bytes.empty")), {
      status: Success,
      body: b"",
    })
    assert_eq(transport.call(Handle, event("bytes.unused")), {
      status: Success,
      body: b"",
    })
  })
}

///|
async test "a response with a length and no data loses the plugin" {
  with_transport(@plugins_abi.NativePlugin::load(fixture_bytes()), transport => {
    let fault = try {
      ignore(transport.call(Handle, event("bytes.lost")))
      fail("the call gave a response")
    } catch {
      @plugins.TransportFault::Lost(reason) => reason
      error => fail("unexpected error \{error}")
    }
    assert_eq(fault, "the plugin gave a response length with no response data")
  })
}

///|
async test "an unknown status is a failure that names the status" {
  with_transport(@plugins_abi.NativePlugin::load(fixture_bytes()), transport => {
    assert_eq(transport.call(Handle, event("bytes.status")), {
      status: Failure,
      body: @utf8.encode("the plugin gave the unknown status 9: odd"),
    })
  })
}

///|
async test "the host releases 1000 responses of 1 MiB, and its memory does not grow" {
  with_transport(@plugins_abi.NativePlugin::load(fixture_bytes()), transport => {
    let request = event("bytes.large")
    let mut early = 0L
    for index in 0..<1000 {
      let response = transport.call(Handle, request)
      guard response.body.length() == 1024 * 1024 &&
        response.body[1000] == (1000 % 256).to_byte() else {
        fail("call \{index} gave a wrong response")
      }
      if index == 99 {
        early = resident_bytes()
      }
      // A native call blocks the thread, and the async tests of this package share one
      // event loop. Without a pause, the 1000 calls hold up the waker tests for seconds.
      @async.pause()
    }
    let late = resident_bytes()
    assert_true(early > 0 && late > 0)
    // 900 kept responses would add about 900 MiB.
    let growth = (late - early) / 1024L / 1024L
    assert_true(growth < 128L, msg="the memory grew by \{growth} MiB")
  })
}

///|
async test "a native plugin in the host process reports that its call limit is not enforced" {
  with_transport(@plugins_abi.NativePlugin::load(acme_heartbeat()), transport => {
    assert_eq(transport.enforcement(), NotEnforced)
  })
}

///|
fn builder() -> @hosting.HostBuilder[Unit] raise {
  @hosting.builder(
    @lander_core.AppName::parse("native-host"),
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander_core.AbsolutePath::root(),
  )
  |> @hosting.files(@config.FileTree::new())
  |> @hosting.error_report((_, _) => ())
}

///|
/// Check that the host run succeeded, and name the failures when it did not.
fn assert_success(outcome : @hosting.RunOutcome) -> Unit raise {
  let failures = outcome.failures().map(error => error.to_string())
  assert_eq(
    outcome.exit_code(),
    @hosting.ExitCode::success(),
    msg=failures.join("; "),
  )
}

///|
/// Run a host with the waker plugin. `command` gets the running plugin.
async fn run_waker(
  command : async (@plugins_hosting.RunningPlugin) -> Unit,
) -> @hosting.RunOutcome {
  let plugin = @plugins_abi.NativePlugin::load(fixture_waker())
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = builder()
      |> @plugins_hosting.plugin_service(plugins, "waker", plugin, started=plugin => {
        running.val = Some(plugin)
      })
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => command(running.val.unwrap()))
  })
}

///|
async fn ticks(plugin : @plugins_hosting.RunningPlugin) -> String {
  let name = @plugins.EventName::parse("waker.count")
  @utf8.decode(plugin.send(name, b""))
}

///|
async test "a wake request from a thread of an idle plugin gives one tick within 100 ms" {
  let outcome = run_waker(plugin => {
    // The thread asks for a tick 30 ms after the call returns.
    let later = @plugins.EventName::parse("waker.later")
    ignore(plugin.send(later, b"\x1e\x00\x00\x00"))
    let asked = @async.now() + 30L
    while ticks(plugin) == "0" {
      assert_true(
        @async.now() - asked < 3000L,
        msg="no tick after a wake request",
      )
      @async.sleep(5)
    }
    // The driver looks at the flag each 50 ms, which `driver_wbtest.mbt` proves with no
    // clock. This bound is wide, because the workspace tests share a loaded CI machine.
    let elapsed = @async.now() - asked
    assert_true(elapsed < 1000L, msg="the tick came after \{elapsed} ms")
    @async.sleep(200)
    assert_eq(ticks(plugin), "1")
  })
  assert_success(outcome)
}

///|
async test "100 wake requests during one call give one tick after that call" {
  let outcome = run_waker(plugin => {
    ignore(plugin.send(@plugins.EventName::parse("waker.burst"), b""))
    @async.sleep(300)
    assert_eq(ticks(plugin), "1")
  })
  assert_success(outcome)
}

///|
async test "two linked native plugins run in one host as separate services" {
  let heartbeat = @plugins_abi.NativePlugin::load(acme_heartbeat())
  let audit = @plugins_abi.NativePlugin::load(acme_audit())
  let running : Map[String, @plugins_hosting.RunningPlugin] = Map([])
  let outcome = @plugins_hosting.with_plugins(plugins => {
    let host = builder()
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        heartbeat,
        settings=_ => @conformance.settings(seconds(60)),
        started=plugin => running["heartbeat"] = plugin,
      )
      |> @plugins_hosting.plugin_service(plugins, "audit", audit, started=plugin => {
        running["audit"] = plugin
      })
      |> @hosting.build(_ => ())
    @hosting.run(host, _ => {
      let record = @plugins.EventName::parse("audit.record")
      assert_eq(running["audit"].send(record, b""), b"1")
      assert_eq(running["audit"].send(record, b""), b"2")
      assert_eq(
        running["heartbeat"].send(@conformance.count_event(), b""),
        b"0",
      )
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(running["heartbeat"].description().name().to_string(), "heartbeat")
  assert_eq(running["audit"].description().name().to_string(), "audit")
}
