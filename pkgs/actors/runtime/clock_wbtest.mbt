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
