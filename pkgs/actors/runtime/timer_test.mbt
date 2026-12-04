///|
fn count(value : Int32) -> @actors.MessageCount {
  @actors.MessageCount::from_int(value) catch {
    _ => abort("a valid message count")
  }
}

///|
/// An actor that writes each message to the log. It waits for the gate after
/// a message that starts with "hold".
fn start_recorder(
  scope : @actors.Scope,
  log : Array[String],
  gate : @aio.Queue[Unit],
  mailbox~ : @actors.MailboxPolicy = @actors.MailboxPolicy::default(),
) -> @actors.Actor[String, Unit] raise {
  scope.start((), mailbox~, (_, text : String) => {
    log.push(text)
    if text.has_prefix("hold") {
      gate.get()
    }
    @actors.Continue(())
  })
}

///|
fn new_gate() -> @aio.Queue[Unit] {
  @aio.Queue(kind=Unbounded)
}

///|
async test "SEND-1: a scheduled send arrives once after its delay" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let session = start_recorder(scope, log, new_gate()).to_ref().to_subject()
    let timer = scope.send_after(session, secs(30), "expire")
    clock.advance(limit(29999))
    assert_eq(log, [])
    clock.advance(limit(1))
    assert_eq(log, ["expire"])
    clock.advance(secs(300))
    assert_eq(log, ["expire"])
    assert_eq(timer.cancel(), AlreadyFired)
  })
}

///|
async test "SEND-1: cancel before the delay ends stops the send" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let session = start_recorder(scope, log, new_gate()).to_ref().to_subject()
    let timer = scope.send_after(session, secs(30), "expire")
    clock.advance(secs(29))
    assert_eq(timer.cancel(), Stopped)
    assert_eq(timer.cancel(), Stopped)
    clock.advance(secs(300))
    // A cancel before the task of the timer has started.
    assert_eq(scope.send_after(session, secs(1), "never").cancel(), Stopped)
    clock.advance(secs(300))
  })
  assert_eq(log, [])
}

///|
async test "SEND-1: cancel after the admission keeps the message queued" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let session = start_recorder(scope, log, gate)
    session.send("hold")
    let timer = scope.send_after(session.to_ref().to_subject(), secs(1), "tick")
    clock.advance(secs(1))
    assert_eq(session.queued_count(), 1)
    assert_eq(timer.cancel(), AlreadyFired)
    assert_eq(session.queued_count(), 1)
    gate.put(())
    session.drain()
  })
  assert_eq(log, ["hold", "tick"])
}

///|
async test "SEND-1: scope exit cancels a timer that has not fired" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, outer => {
    let session = start_recorder(outer, log, new_gate()).to_ref().to_subject()
    let timer = @actors.scope(clock~, inner => {
      inner.send_after(session, secs(1), "expire")
    })
    assert_eq(timer.cancel(), Stopped)
    clock.advance(secs(10))
  })
  assert_eq(log, [])
}

///|
async test "SEND-1: an ended scope rejects a new timer" {
  let log : Array[String] = []
  @actors.scope(outer => {
    let session = start_recorder(outer, log, new_gate()).to_ref().to_subject()
    let ended = @actors.scope(inner => inner)
    let outcomes = []
    for
      start in [
        () => ended.send_after(session, secs(1), "a"),
        () => {
          ended.send_repeated(
            session,
            @actors.Schedule::fixed_delay(secs(1)),
            "b",
          )
        },
      ] {
      let outcome = try {
        ignore(start())
        "started"
      } catch {
        @actors.ScopeClosed => "scope closed"
        _ => "other"
      }
      outcomes.push(outcome)
    }
    assert_eq(outcomes, ["scope closed", "scope closed"])
  })
}

///|
async test "SEND-1: timers and receive time limits share one order" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let recorder = start_recorder(scope, log, new_gate()).to_ref().to_subject()
    ignore(scope.send_after(recorder, secs(3), "timer at 3"))
    note_after(scope, log, secs(2), "limit at 2")
    ignore(scope.send_after(recorder, secs(1), "timer at 1"))
    clock.advance(secs(5))
  })
  assert_eq(log, ["timer at 1", "limit at 2", "timer at 3"])
}

///|
async test "SEND-1: a timer waits for space in a full mailbox and loses no message" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let worker = start_recorder(scope, log, gate, mailbox=capacity(1))
    worker.send("hold")
    clock.advance(limit(1))
    worker.send("queued")
    let timer = scope.send_after(worker.to_ref().to_subject(), secs(1), "tick")
    clock.advance(secs(5))
    assert_eq(worker.queued_count(), 1)
    gate.put(())
    clock.advance(limit(1))
    assert_eq(log, ["hold", "queued", "tick"])
    assert_eq(timer.cancel(), AlreadyFired)
  })
}

///|
async test "SEND-1: a timer that is cancelled while it waits for space sends nothing" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  let timer : Ref[@actors.Timer?] = Ref(None)
  let outcomes = []
  @actors.scope(clock~, scope => {
    let worker = scope.start((), mailbox=capacity(1), (_, text : String) => {
      log.push(text)
      if text == "hold" {
        gate.get()
      }
      if text == "queued" && timer.val is Some(timer) {
        // Taking this message made space and woke the waiting timer, but the
        // timer has not run yet.
        outcomes.push(timer.cancel())
      }
      @actors.Continue(())
    })
    worker.send("hold")
    clock.advance(limit(1))
    worker.send("queued")
    timer.val = Some(
      scope.send_after(worker.to_ref().to_subject(), secs(1), "tick"),
    )
    clock.advance(secs(5))
    gate.put(())
    clock.advance(secs(5))
  })
  assert_eq(outcomes, [Stopped])
  assert_eq(log, ["hold", "queued"])
}

///|
async test "SEND-1: a timer to an ended actor is not a scope failure" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let session = start_recorder(scope, log, new_gate())
    let subject = session.to_ref().to_subject()
    let single = scope.send_after(subject, secs(5), "late")
    let repeated = scope.send_repeated(
      subject,
      @actors.Schedule::fixed_delay(secs(1)),
      "tick",
    )
    clock.advance(secs(2))
    ignore(session.close())
    session.join()
    clock.advance(secs(10))
    assert_eq(single.cancel(), Stopped)
    assert_eq(repeated.cancel(), Stopped)
  })
  assert_eq(log, ["tick", "tick"])
}

///|
async test "SEND-1: an error of a custom destination fails the scope of the timer" {
  let clock = @actors.TestClock::new()
  let broken : @actors.Subject[String] = @actors.Subject::new(
    send=text => raise Failure::Failure("no \{text}"),
    try_send=_ => Accepted,
  )
  let outcome = try {
    @actors.scope(clock~, scope => {
      ignore(scope.send_after(broken, secs(1), "tick"))
      clock.advance(secs(1))
    })
    "no failure"
  } catch {
    Failure::Failure(text) => text
    error => raise error
  }
  assert_eq(outcome, "no tick")
}

///|
async test "SEND-2: a repeated send obeys its count limit" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let worker = start_recorder(scope, log, new_gate()).to_ref().to_subject()
    let schedule = @actors.Schedule::fixed_delay(secs(1)).up_to(count(3))
    let timer = scope.send_repeated(worker, schedule, "tick")
    clock.advance(secs(2))
    assert_eq(log.length(), 2)
    clock.advance(secs(8))
    assert_eq(timer.cancel(), AlreadyFired)
  })
  assert_eq(log, ["tick", "tick", "tick"])
}

///|
async test "SEND-2: a repeated send uses the growing delays of its schedule" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let worker = start_recorder(scope, log, new_gate()).to_ref().to_subject()
    let schedule = @actors.Schedule::exponential(first=secs(1), maximum=secs(4))
    ignore(scope.send_repeated(worker, schedule, "try"))
    for second in 1..<16 {
      ignore(scope.send_after(worker, secs(second), "\{second}"))
    }
    clock.advance(secs(15))
  })
  // Attempts at 1, 3, 7, 11 and 15 seconds.
  let before = []
  for index, text in log {
    if text == "try" && index > 0 {
      before.push(log[index - 1])
    }
  }
  assert_eq(log[0], "try")
  // The other messages of the same moment started later at 3 seconds and
  // earlier at 7, 11 and 15 seconds.
  assert_eq(before, ["3", "7", "11", "15"])
}

///|
async test "SEND-2: a delay starts at the admission of the previous message" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let worker = start_recorder(scope, log, gate, mailbox=capacity(1))
    worker.send("hold")
    clock.advance(limit(1))
    worker.send("queued")
    let subject = worker.to_ref().to_subject()
    ignore(
      scope.send_repeated(
        subject,
        @actors.Schedule::fixed_delay(secs(10)),
        "tick",
      ),
    )
    // The tick is due at 10 seconds and waits 2 seconds for space.
    clock.advance(secs(12))
    assert_eq(log, ["hold"])
    gate.put(())
    clock.advance(limit(9999))
    assert_eq(log, ["hold", "queued", "tick"])
    clock.advance(limit(1))
    assert_eq(log, ["hold", "queued", "tick", "tick"])
  })
}

///|
async test "SEND-2: cancel and scope exit stop a repeated send" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, outer => {
    let worker = start_recorder(outer, log, new_gate()).to_ref().to_subject()
    let second = @actors.Schedule::fixed_delay(secs(1))
    let cancelled = outer.send_repeated(worker, second, "a")
    clock.advance(secs(2))
    assert_eq(cancelled.cancel(), Stopped)
    clock.advance(secs(5))
    assert_eq(log, ["a", "a"])
    @actors.scope(clock~, inner => {
      ignore(inner.send_repeated(worker, second, "b"))
      clock.advance(secs(1))
    })
    clock.advance(secs(5))
  })
  assert_eq(log, ["a", "a", "b"])
}

///|
async test "SEND-2: an actor cancels its own repeated send from its handler" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let timer : Ref[@actors.Timer?] = Ref(None)
    let worker = scope.start(0, (seen, text : String) => {
      log.push(text)
      if seen == 1 && timer.val is Some(timer) {
        ignore(timer.cancel())
      }
      @actors.Continue(seen + 1)
    })
    timer.val = Some(
      scope.send_repeated(
        worker.to_ref().to_subject(),
        @actors.Schedule::fixed_delay(secs(1)),
        "tick",
      ),
    )
    clock.advance(secs(10))
  })
  assert_eq(log, ["tick", "tick"])
}

///|
async test "SEND-1: a timer also sends to a queue and through contramap on the real clock" {
  let queue : @aio.Queue[String] = @aio.Queue(kind=Unbounded)
  @actors.scope(scope => {
    let numbers = @actors.Subject::from_queue(queue).contramap((number : Int32) => {
      "number \{number}"
    })
    ignore(
      scope.send_repeated(
        numbers,
        @actors.Schedule::fixed_delay(limit(1)).up_to(count(2)),
        7,
      ),
    )
    assert_eq(queue.get(), "number 7")
    assert_eq(queue.get(), "number 7")
  })
}

///|
async test "SEND-1: a timer to an ended actor gives one undelivered event" {
  let clock = @actors.TestClock::new()
  let events = @actors.RuntimeEvents::new()
  let log = []
  @actors.scope(events~, clock~, scope => {
    ignore(events.subscribe(scope, event_log(log)))
    let session = scope.start((), (_, _ : String) => @actors.Stop)
    ignore(
      scope.send_repeated(
        session.to_ref().to_subject(),
        @actors.Schedule::fixed_delay(secs(1)),
        "tick",
      ),
    )
    clock.advance(secs(10))
  })
  // The first tick ends the actor. The second one finds it closed.
  assert_eq(log.filter(text => text.contains("ndelivered")).length(), 1)
}
