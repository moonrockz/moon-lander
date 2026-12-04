///|
async test "CLK-2: a test clock starts at zero and moves only by advances" {
  let clock = TestClock::new()
  assert_eq(clock.now, 0L)
  clock.advance(@lander_core.TimeLimit::seconds(2))
  assert_eq(clock.now, 2000L)
  clock.settle()
  assert_eq(clock.now, 2000L)
  clock.advance(@lander_core.TimeLimit::millis(1))
  assert_eq(clock.now, 2001L)
}

///|
async test "CLK-2: ended and cancelled waits leave no entry in the test clock" {
  let clock = TestClock::new()
  scope(clock~, scope => {
    let silent = scope.start([], (kept, reply : Reply[Int32]) => {
      kept.push(reply)
      Continue(kept)
    })
    let asked = Ref(0)
    let ask = () => {
      ignore(
        silent.try_ask(reply => reply, timeout=Within(default_cleanup_limit())),
      )
      asked.val += 1
    }
    let cancel = (scope.spawn_task)(ask)
    ignore((scope.spawn_task)(ask))
    clock.settle()
    assert_eq(clock.waits.length(), 2)
    cancel()
    clock.settle()
    assert_eq(clock.waits.length(), 1)
    clock.advance(default_cleanup_limit())
    assert_eq(clock.waits.length(), 0)
    assert_eq(asked.val, 1)
    // Scope exit removes the wait of this one.
    ignore((scope.spawn_task)(ask))
    clock.settle()
    assert_eq(clock.waits.length(), 1)
  })
  assert_eq(clock.waits.length(), 0)
}

///|
async test "SEND-1: ended timers leave no exit hook and no wait" {
  let clock = TestClock::new()
  scope(clock~, scope => {
    let worker = scope.start((), (_, _ : Int32) => Continue(()))
    let subject = worker.to_ref().to_subject()
    let second = @lander_core.TimeLimit::seconds(1)
    for number in 0..<50 {
      ignore(scope.send_after(subject, second, number))
      ignore(scope.send_after(subject, second, number).cancel())
    }
    assert_eq(scope.exits.length(), 100)
    clock.advance(second)
    assert_eq(scope.exits.length(), 0)
    assert_eq(clock.waits.length(), 0)
    // Scope exit ends these two.
    ignore(scope.send_after(subject, second, 1))
    ignore(
      scope.send_repeated(subject, @policy.Schedule::fixed_delay(second), 2),
    )
    clock.settle()
    assert_eq(clock.waits.length(), 2)
  })
  assert_eq(clock.waits.length(), 0)
}

///|
async test "TIMER-1: a key is free again when its timer and its messages are gone" {
  let clock = TestClock::new()
  let gate : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let table : Ref[Timers[Int32, Int32]?] = Ref(None)
  scope(clock~, scope => {
    let actor = scope.spawn(context => {
      table.val = Some(context.timers())
      receive_all(message => if message == 0 { gate.get() })
    })
    actor.send(0)
    clock.settle()
    let timers = table.val.unwrap()
    let second = @lander_core.TimeLimit::seconds(1)
    let twice = @policy.Schedule::fixed_delay(second).up_to(
      @policy.MessageCount::from_int(2),
    )
    for key in 0..<20 {
      timers.start_single(key, second, 1)
      timers.start_repeated(100 + key, twice, 1)
    }
    clock.advance(second)
    clock.advance(second)
    // The timers have ended, but their messages are in the mailbox.
    assert_eq(timers.entries.length(), 40)
    assert_eq(actor.queued_count(), 60)
    timers.cancel(100)
    assert_eq(actor.queued_count(), 58)
    gate.put(())
    clock.settle()
    assert_eq(timers.entries.length(), 0)
    assert_false(actor.target.mailbox.has_stale)
  })
  assert_eq(clock.waits.length(), 0)
}

///|
async test "TIMER-1: a replacement before the timer task runs leaves nothing" {
  let clock = TestClock::new()
  scope(clock~, scope => {
    let actor : Actor[Int32, Int32] = scope.spawn(context => {
      let timers : Timers[Int32, Int32] = context.timers()
      for _ in 0..<50 {
        timers.start_single(1, @lander_core.TimeLimit::seconds(1), 1)
      }
      receive()
    })
    clock.settle()
    assert_eq(clock.waits.length(), 1)
    clock.advance(@lander_core.TimeLimit::seconds(1))
    assert_eq(actor.join(), 1)
  })
  assert_eq(clock.waits.length(), 0)
}
