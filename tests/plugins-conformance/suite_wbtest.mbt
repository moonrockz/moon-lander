///|
/// Run an async function that never waits. It needs no event loop, so it also runs
/// on wasm-gc.
fn run_now(body : async () -> Unit) -> Unit raise {
  let outcome : Ref[Result[Unit, Error]?] = Ref(None)
  start_async(() => {
    outcome.val = Some(
      try {
        body()
        Ok(())
      } catch {
        error => Err(error)
      },
    )
  })
  match outcome.val {
    Some(Ok(_)) => ()
    Some(Err(error)) => raise error
    None => fail("the function waited")
  }
}

///|
fn start_async(body : async () -> Unit noraise) -> Unit = "%async.run"

///|
test "a MoonBit service passes the suite" {
  for scenario in scenarios() {
    let recorder = LogRecorder::new()
    let instance = heartbeat().instance(recorder.log())
    scenario.check_calls(recorder, (operation, request) => {
      instance.respond(operation, request)
    })
  }
}

///|
test "the MoonBit transport passes the suite" {
  for scenario in scenarios() {
    run_now(() => scenario.check_plugin(heartbeat()))
  }
}

///|
test "the suite finds a plugin that breaks it" {
  let silent = @plugins.Service::new(heartbeat().description(), (_, _) => {
    @plugins.RunningService::new(Idle)
  })
  for scenario in scenarios() {
    let failed = try {
      run_now(() => scenario.check_plugin(silent))
      false
    } catch {
      _ => true
    }
    assert_true(failed, msg=scenario.name)
  }
}

///|
test "the MoonBit transport does not enforce a limit" {
  run_now(() => {
    let plugin : &@plugins.Plugin = heartbeat()
    plugin.connect(
      LogRecorder::new().log(),
      @lander_core.TimeLimit::seconds(5),
      transport => assert_eq(transport.enforcement(), NotEnforced),
    )
  })
}
