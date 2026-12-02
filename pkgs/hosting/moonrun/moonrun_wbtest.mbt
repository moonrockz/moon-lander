///|
/// Run `drive` in a task, wait until `ready` is true, then cancel the task, as
/// a signal of Moonrun cancels the root task. Give how the process ends.
async fn[S] drive_and_cancel(
  host : @hosting.Host[S],
  command : @hosting.Hook[S],
  ready : Ref[Bool],
  finalize? : Finalizer,
  completed? : Completion,
) -> Termination {
  let termination : Ref[Termination?] = Ref(None)
  @async.with_task_group(group => {
    let task = group.spawn(
      () => termination.val = Some(drive(host, command, finalize, completed)),
      allow_failure=true,
    )
    while !ready.val {
      @async.pause()
    }
    task.cancel()
  })
  termination.val.unwrap()
}

///|
fn describe(termination : Termination) -> String {
  match termination {
    Exit(code) => "exit \{code.to_int()}"
    BySignal => "signal"
  }
}

///|
fn app() -> @lander_core.AppName {
  @lander_core.AppName::parse("moonrun") catch {
    _ => abort("the app name is valid")
  }
}

///|
async test "a service that waits starts in order and the run does not suspend" {
  let log = []
  let host = @hosting.builder(app(), [])
    |> @hosting.service(
      "listener",
      start=_ => {
        // An accept loop waits for its socket before the start ends.
        @async.sleep(5)
        log.push("listener.start")
      },
      stop=_ => log.push("listener.stop"),
    )
    |> @hosting.service("worker", start=_ => log.push("worker.start"), stop=_ => {
      log.push("worker.stop")
    })
    |> @hosting.build(_ => ())
  let mut reason = None
  let termination = drive(
    host,
    ctx => {
      log.push("command")
      ctx.lifetime.stop_application()
      // The command waits until the stop request cancels it.
      @async.sleep(10000)
      log.push("command must be cancelled")
    },
    None,
    Some((outcome, _) => reason = Some(outcome.stop_reason())),
  )
  @expect.expect(log).to_equal([
    "listener.start", "worker.start", "command", "worker.stop", "listener.stop",
  ])
  @expect.expect(reason is Some(Requested)).to_be_true()
  @expect.expect(describe(termination)).to_equal("exit 0")
}

///|
async test "a command that waits 10 ms ends with code 0 after the stop hooks" {
  let log = []
  let host = @hosting.builder(app(), [])
    |> @hosting.service("a", stop=_ => log.push("a.stop"))
    |> @hosting.service("b", stop=_ => log.push("b.stop"))
    |> @hosting.build(_ => ())
  let termination = drive(
    host,
    _ => {
      @async.sleep(10)
      log.push("command")
    },
    None,
    None,
  )
  @expect.expect(log).to_equal(["command", "b.stop", "a.stop"])
  @expect.expect(describe(termination)).to_equal("exit 0")
}

///|
async test "a help request runs no factory or hook and ends with code 0" {
  let log = []
  let host = @hosting.builder(app(), ["--help"])
    |> @hosting.service("a", start=_ => log.push("a.start"))
    |> @hosting.build(_ => log.push("factory"))
  let termination = drive(host, _ => log.push("command"), None, None)
  @expect.expect(log).to_equal([])
  @expect.expect(describe(termination)).to_equal("exit 0")
}

///|
async test "a failure of the command ends with code 1" {
  let reports = []
  let host = @hosting.builder(app(), [])
    |> @hosting.error_report((error, code) => {
      reports.push(code.to_int())
      ignore(error)
    })
    |> @hosting.build(_ => ())
  let termination = drive(host, _ => fail("broken"), None, None)
  @expect.expect(reports).to_equal([1])
  @expect.expect(describe(termination)).to_equal("exit 1")
}

///|
async test "a signal stop runs every stop hook and ends by the signal" {
  let log = []
  let ready = Ref(false)
  let finalized = []
  let completions = []
  let host = @hosting.builder(app(), [])
    |> @hosting.service("a", start=_ => log.push("a.start"), stop=_ => {
      log.push("a.stop")
    })
    |> @hosting.service(
      "b",
      start=_ => log.push("b.start"),
      stopping=ctx => {
        log.push(
          if ctx.lifetime.stop_reason() is Some(Signal(Unidentified)) {
            "b.stopping=Signal(Unidentified)"
          } else {
            "b.stopping=other"
          },
        )
      },
      stop=_ => {
        // The stop phase is protected from the cancellation of the signal.
        @async.sleep(50)
        log.push("b.stop")
      },
    )
    |> @hosting.build(_ => ())
  let termination = drive_and_cancel(
    host,
    _ => {
      ready.val = true
      @async.sleep(10000)
      log.push("command must be cancelled")
    },
    ready,
    finalize=code => {
      finalized.push(code.to_int())
      code
    },
    completed=(outcome, code) => {
      completions.push(
        (
          outcome.stop_reason() is Signal(Unidentified),
          outcome.exit_code().to_int(),
          code.to_int(),
        ),
      )
    },
  )
  @expect.expect(log).to_equal([
    "a.start", "b.start", "b.stopping=Signal(Unidentified)", "b.stop", "a.stop",
  ])
  @expect.expect(finalized).to_equal([1])
  @expect.expect(completions).to_equal([(true, 1, 1)])
  @expect.expect(describe(termination)).to_equal("signal")
}

///|
async test "a stop hook that does not end is cancelled after the shutdown timeout" {
  let reports = []
  let host = @hosting.builder(app(), [])
    |> @hosting.shutdown_timeout(@lander_core.TimeLimit::millis(100))
    |> @hosting.error_report((error, code) => {
      reports.push((error is @hosting.ShutdownTimedOut(_), code.to_int()))
    })
    |> @hosting.service("slow", stop=_ => @async.sleep(10000))
    |> @hosting.build(_ => ())
  let termination = drive(host, _ => (), None, None)
  @expect.expect(reports).to_equal([(true, 1)])
  @expect.expect(describe(termination)).to_equal("exit 1")
}

///|
async test "a shutdown timeout after a signal still ends by the signal" {
  let ready = Ref(false)
  let reports = []
  let host = @hosting.builder(app(), [])
    |> @hosting.shutdown_timeout(@lander_core.TimeLimit::millis(100))
    |> @hosting.error_report((error, code) => {
      reports.push((error is @hosting.ShutdownTimedOut(_), code.to_int()))
    })
    |> @hosting.service("slow", stop=_ => @async.sleep(10000))
    |> @hosting.build(_ => ())
  let termination = drive_and_cancel(
    host,
    _ => {
      ready.val = true
      @async.sleep(10000)
    },
    ready,
  )
  @expect.expect(reports).to_equal([(true, 1)])
  @expect.expect(describe(termination)).to_equal("signal")
}

///|
async test "a finalizer that raises changes code 0 to 1 and keeps other codes" {
  for
    (application, expected) in [
      (@hosting.ExitCode::success(), 1),
      (@hosting.ExitCode::from_int(7), 7),
    ] {
    let host = @hosting.builder(app(), []) |> @hosting.build(_ => ())
    let termination = drive(
      host,
      ctx => ctx.lifetime.set_exit_code(application),
      Some(_ => fail("finalizer failed")),
      None,
    )
    @expect.expect(describe(termination)).to_equal("exit \{expected}")
  }
}

///|
async test "the completion callback gets the finalized code and can fail" {
  let seen = []
  let host = @hosting.builder(app(), []) |> @hosting.build(_ => ())
  let termination = drive(
    host,
    _ => (),
    Some(_ => @hosting.ExitCode::from_int(5)),
    Some((_, code) => seen.push(code.to_int())),
  )
  @expect.expect(seen).to_equal([5])
  @expect.expect(describe(termination)).to_equal("exit 5")
  let failed = drive(host, _ => (), None, Some((_, _) => fail("sink failed")))
  @expect.expect(describe(failed)).to_equal("exit 1")
}
