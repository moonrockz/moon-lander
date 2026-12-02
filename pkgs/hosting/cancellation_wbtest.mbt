///|
/// Run `host` in a task, wait until `ready` is true, then cancel the task, as a
/// signal of the Moonrun driver cancels the whole event loop. Give the outcome.
async fn[S] run_and_cancel(
  host : Host[S],
  command : Hook[S],
  ready : Ref[Bool],
  cancellation~ : CancellationStop,
) -> RunOutcome {
  let outcome : Ref[RunOutcome?] = Ref(None)
  @async.with_task_group(group => {
    let task = group.spawn(
      () => outcome.val = Some(run(host, command, cancellation~)),
      allow_failure=true,
    )
    while !ready.val {
      @async.pause()
    }
    task.cancel()
  })
  outcome.val.unwrap()
}

///|
async test "an outer cancellation is a signal stop with the unidentified signal" {
  let log = []
  let ready = Ref(false)
  let reasons = []
  let host = builder(@lander_core.AppName::parse("moonrun"), [])
    |> service("a", start=_ => log.push("a.start"), stop=_ => log.push("a.stop"))
    |> service(
      "b",
      start=_ => log.push("b.start"),
      stopping=ctx => reasons.push(ctx.lifetime.stop_reason()),
      stop=_ => {
        log.push("b.stop.begin")
        @async.sleep(20)
        log.push("b.stop.end")
      },
    )
    |> build(_ => ())
  let result = run_and_cancel(
    host,
    _ => {
      defer log.push("command.defer")
      ready.val = true
      @async.sleep(10000)
      log.push("command must be cancelled")
    },
    ready,
    cancellation=AsUnidentifiedSignal,
  )
  @expect.expect(log).to_equal([
    "a.start", "b.start", "command.defer", "b.stop.begin", "b.stop.end", "a.stop",
  ])
  @expect.expect(reasons.length()).to_equal(1)
  @expect.expect(reasons[0] is Some(Signal(Unidentified))).to_be_true()
  @expect.expect(result.reason is Signal(Unidentified)).to_be_true()
  @expect.expect(result.signal).to_equal(Some(Unidentified))
  @expect.expect(result.exit_code().to_int()).to_equal(1)
  @expect.expect(result.failures().length()).to_equal(0)
}

///|
async test "an outer cancellation stays a requested stop by default" {
  let log = []
  let ready = Ref(false)
  let host = builder(@lander_core.AppName::parse("moonrun"), [])
    |> service("a", start=_ => log.push("a.start"), stop=_ => log.push("a.stop"))
    |> build(_ => ())
  let result = run_and_cancel(
    host,
    _ => {
      ready.val = true
      @async.sleep(10000)
    },
    ready,
    cancellation=AsRequest,
  )
  @expect.expect(log).to_equal(["a.start", "a.stop"])
  @expect.expect(result.reason is Requested).to_be_true()
  @expect.expect(result.signal).to_equal(None)
  @expect.expect(result.exit_code().to_int()).to_equal(0)
}

///|
async test "an outer cancellation in a start hook stops only the started services" {
  let log = []
  let ready = Ref(false)
  let host = builder(@lander_core.AppName::parse("moonrun"), [])
    |> service("a", start=_ => log.push("a.start"), stop=_ => log.push("a.stop"))
    |> service(
      "b",
      start=_ => {
        ready.val = true
        @async.sleep(10000)
        log.push("b.start must be cancelled")
      },
      stop=_ => log.push("b.stop"),
    )
    |> service("c", start=_ => log.push("c.start"), stop=_ => log.push("c.stop"))
    |> build(_ => ())
  let result = run_and_cancel(
    host,
    _ => log.push("command"),
    ready,
    cancellation=AsUnidentifiedSignal,
  )
  @expect.expect(log).to_equal(["a.start", "a.stop"])
  @expect.expect(result.reason is Signal(Unidentified)).to_be_true()
  @expect.expect(result.exit_code().to_int()).to_equal(1)
}

///|
async test "a stop request of the command is not a signal with the option" {
  let log = []
  let result = builder(@lander_core.AppName::parse("moonrun"), [])
    |> service("a", start=_ => log.push("a.start"), stop=_ => log.push("a.stop"))
    |> build(_ => ())
    |> run(cancellation=AsUnidentifiedSignal, _ => {
      log.push("command")
      raise StopRequested::StopRequested
    })
  @expect.expect(log).to_equal(["a.start", "command", "a.stop"])
  @expect.expect(result.reason is Requested).to_be_true()
  @expect.expect(result.signal).to_equal(None)
  @expect.expect(result.exit_code().to_int()).to_equal(0)
}

///|
async test "a stop application during the command is not a signal with the option" {
  let result = builder(@lander_core.AppName::parse("moonrun"), [])
    |> build(_ => ())
    |> run(cancellation=AsUnidentifiedSignal, ctx => {
      ctx.lifetime.stop_application(exit_code=ExitCode::from_int(4))
      @async.sleep(10000)
    })
  @expect.expect(result.reason is Requested).to_be_true()
  @expect.expect(result.signal).to_equal(None)
  @expect.expect(result.exit_code().to_int()).to_equal(4)
}

///|
async test "a shutdown timeout is not a signal with the option" {
  let log = []
  let result = builder(@lander_core.AppName::parse("moonrun"), [])
    |> shutdown_timeout(@lander_core.TimeLimit::millis(20))
    |> error_report((_, _) => ())
    |> service("a", stop=ctx => {
      log.push("a.stop")
      while !ctx.cancelled() {
        @async.pause()
      }
      ctx.check_cancelled()
    })
    |> build(_ => ())
    |> run(cancellation=AsUnidentifiedSignal, _ => log.push("command"))
  @expect.expect(log).to_equal(["command", "a.stop"])
  @expect.expect(result.reason is Completed).to_be_true()
  @expect.expect(result.signal).to_equal(None)
  @expect.expect(result.timed_out).to_be_true()
  @expect.expect(result.exit_code().to_int()).to_equal(1)
}
