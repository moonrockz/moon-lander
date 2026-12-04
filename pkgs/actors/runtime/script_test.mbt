///|
async test "TEST-1: the login receive times out after five seconds of its script" {
  let result = login()
    |> @actors.run_script([Deliver(Hello("ann")), Advance(secs(5))])
  assert_eq(result, Some("timed out"))
}

///|
async test "TEST-1: the login receive finishes when the pin arrives in time" {
  let result = login()
    |> @actors.run_script([
      Deliver(Hello("ann")),
      Advance(limit(4999)),
      Deliver(Credentials(7)),
      Advance(secs(60)),
    ])
  assert_eq(result, Some("ann:7"))
}

///|
async test "TEST-1: a script gives no result while the receive waits" {
  let result = login()
    |> @actors.run_script([Deliver(Hello("ann")), Advance(limit(4999))])
  assert_eq(result, None)
  assert_eq(login() |> @actors.run_script([]), None)
}

///|
async test "TEST-1: deliveries in sequence are together in the mailbox" {
  let both = @actors.receive().bind(first => {
    @actors.poll(on_empty=() => @actors.done("nothing")).map(second => {
      [first, second]
    })
  })
  assert_eq(
    both |> @actors.run_script([Deliver("a"), Deliver("b")]),
    Some(["a", "b"]),
  )
  assert_eq(
    both |> @actors.run_script([Deliver("a"), Advance(limit(1)), Deliver("b")]),
    Some(["a", "nothing"]),
  )
}

///|
async test "TEST-1: an error of a receive ends its script" {
  let failing = @actors.receive().bind(text => {
    if text == "bad" {
      raise Failure::Failure("bad message")
    }
    @actors.done(text)
  })
  let outcome = try {
    ignore(failing |> @actors.run_script([Deliver("bad"), Advance(secs(1))]))
    "no error"
  } catch {
    Failure::Failure(text) => text
    error => raise error
  }
  assert_eq(outcome, "bad message")
}

///|
async test "TEST-1: a script shares its clock with a scope" {
  let clock = @actors.TestClock::new()
  let result = @actors.scope(clock~, scope => {
    let silent = scope.start([], (kept, reply : @actors.Reply[Int32]) => {
      kept.push(reply)
      @actors.Continue(kept)
    })
    let asking = @actors.receive().bind(text => {
      match silent.try_ask(reply => reply, timeout=Within(secs(3))) {
        Some(_) => @actors.done("\{text}: reply")
        None => @actors.done("\{text}: no reply")
      }
    })
    asking |> @actors.run_script([Deliver("a"), Advance(secs(3))], clock~)
  })
  assert_eq(result, Some("a: no reply"))
}

///|
async test "TEST-1: an advance after the end of the receive does not move a shared clock" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let notes = scope.start((), (_, text) => {
      log.push(text)
      @actors.Continue(())
    })
    ignore(scope.send_after(notes.to_ref().to_subject(), secs(60), "due"))
    let result = @actors.receive()
      |> @actors.run_script([Deliver("done"), Advance(secs(60))], clock~)
    assert_eq(result, Some("done"))
    assert_eq(log, [])
    clock.advance(secs(60))
  })
  assert_eq(log, ["due"])
}
