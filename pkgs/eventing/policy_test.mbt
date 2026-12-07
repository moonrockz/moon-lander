///|
test "AttemptCount smart constructor rejects non-positive values and accepts positive values" {
  for bad in [@int.MIN_VALUE, -1, 0] {
    let err = try {
      ignore(@eventing_bridge.AttemptCount::parse(bad))
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(NonPositive(value~)) else {
      fail("expected NonPositive for \{bad}")
    }
    assert_eq(value, bad)
    assert_true(err.unwrap().message().contains(bad.to_string()))
  }
  let first = @eventing_bridge.AttemptCount::first()
  assert_eq(first.to_int(), 1)
  assert_eq(first.to_string(), "1")
  assert_eq(@eventing_bridge.AttemptCount::parse(1), first)
  let second = first.next()
  assert_eq(second.to_int(), 2)
  assert_eq(@eventing_bridge.AttemptCount::parse(2), second)
  assert_true(first < second)
  // Saturates at the largest Int32 (@int.MAX_VALUE) so the positive invariant never breaks.
  let max_attempt = @eventing_bridge.AttemptCount::parse(@int.MAX_VALUE)
  assert_eq(max_attempt.next(), max_attempt)
}

///|
test "BackoffPolicy smart constructor enforces bounds and positive multiplier on each side of every limit" {
  let ms_99 = @lander_core.TimeLimit::millis(99)
  let ms_100 = @lander_core.TimeLimit::millis(100)
  let ms_101 = @lander_core.TimeLimit::millis(101)
  // Invalid bounds: max_delay < initial_delay (99ms < 100ms).
  let below_err = try {
    ignore(
      @eventing_bridge.BackoffPolicy::new(initial_delay=ms_100, max_delay=ms_99),
    )
    None
  } catch {
    e => Some(e)
  }
  guard below_err is Some(MaxDelayBelowInitial(initial~, max~)) else {
    fail("expected MaxDelayBelowInitial")
  }
  assert_eq(initial, ms_100)
  assert_eq(max, ms_99)
  assert_true(below_err.unwrap().message().contains("max_delay"))
  // Boundary valid bounds: max_delay == initial_delay and max_delay > initial_delay.
  let equal = @eventing_bridge.BackoffPolicy::new(
    initial_delay=ms_100,
    max_delay=ms_100,
  )
  assert_eq(equal.initial_delay(), ms_100)
  assert_eq(equal.max_delay(), ms_100)
  assert_eq(equal.multiplier(), 2)
  let above = @eventing_bridge.BackoffPolicy::new(
    initial_delay=ms_100,
    max_delay=ms_101,
  )
  assert_eq(above.max_delay(), ms_101)
  // Invalid multipliers: 0 and -1.
  for bad_mult in [@int.MIN_VALUE, -1, 0] {
    let mult_err = try {
      ignore(
        @eventing_bridge.BackoffPolicy::new(
          initial_delay=ms_100,
          max_delay=ms_101,
          multiplier=bad_mult,
        ),
      )
      None
    } catch {
      e => Some(e)
    }
    guard mult_err is Some(NonPositiveMultiplier(value~)) else {
      fail("expected NonPositiveMultiplier for \{bad_mult}")
    }
    assert_eq(value, bad_mult)
    assert_true(mult_err.unwrap().message().contains(bad_mult.to_string()))
  }
  // Boundary valid multiplier: 1.
  let mult_one = @eventing_bridge.BackoffPolicy::new(
    initial_delay=ms_100,
    max_delay=ms_101,
    multiplier=1,
  )
  assert_eq(mult_one.multiplier(), 1)
  assert_eq(
    mult_one.delay_for_attempt(@eventing_bridge.AttemptCount::parse(100)),
    ms_100,
  )
}

///|
test "BackoffPolicy delay_for_attempt grows exponentially, saturates at max_delay, and never overflows" {
  let initial = @lander_core.TimeLimit::millis(100)
  let cap = @lander_core.TimeLimit::millis(1000)
  let policy = @eventing_bridge.BackoffPolicy::new(
    initial_delay=initial,
    max_delay=cap,
    multiplier=2,
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(1)),
    @lander_core.TimeLimit::millis(100),
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(2)),
    @lander_core.TimeLimit::millis(200),
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(3)),
    @lander_core.TimeLimit::millis(400),
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(4)),
    @lander_core.TimeLimit::millis(800),
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(5)),
    cap,
  )
  assert_eq(
    policy.delay_for_attempt(@eventing_bridge.AttemptCount::parse(100)),
    cap,
  )
  assert_eq(
    policy.delay_for_attempt(
      @eventing_bridge.AttemptCount::parse(@int.MAX_VALUE),
    ),
    cap,
  )
  // Huge multiplier and largest possible TimeLimit must not overflow 64-bit arithmetic.
  let max_limit = @lander_core.TimeLimit::millis(@int.MAX_VALUE)
  let huge = @eventing_bridge.BackoffPolicy::new(
    initial_delay=@lander_core.TimeLimit::millis(1000),
    max_delay=max_limit,
    multiplier=1_000_000_000,
  )
  assert_eq(
    huge.delay_for_attempt(@eventing_bridge.AttemptCount::parse(1)),
    @lander_core.TimeLimit::millis(1000),
  )
  assert_eq(
    huge.delay_for_attempt(@eventing_bridge.AttemptCount::parse(2)),
    max_limit,
  )
  assert_eq(
    huge.delay_for_attempt(@eventing_bridge.AttemptCount::parse(100)),
    max_limit,
  )
  // Fixed backoff cannot fail and always returns the same limit.
  let fixed_limit = @lander_core.TimeLimit::millis(250)
  let fixed = @eventing_bridge.BackoffPolicy::fixed(fixed_limit)
  assert_eq(
    fixed.delay_for_attempt(@eventing_bridge.AttemptCount::first()),
    fixed_limit,
  )
  assert_eq(
    fixed.delay_for_attempt(@eventing_bridge.AttemptCount::parse(50)),
    fixed_limit,
  )
  // Default policy starts at 100 ms, doubles, and caps at 30 s.
  let def = @eventing_bridge.BackoffPolicy::default()
  assert_eq(def.initial_delay(), @lander_core.TimeLimit::millis(100))
  assert_eq(def.max_delay(), @lander_core.TimeLimit::seconds(30))
  assert_eq(def.multiplier(), 2)
  assert_eq(
    def.delay_for_attempt(@eventing_bridge.AttemptCount::parse(100)),
    @lander_core.TimeLimit::seconds(30),
  )
}

///|
test "FailureLimit smart constructor and FailurePolicy::decide enforce limits accurately" {
  for bad in [@int.MIN_VALUE, -1, 0] {
    let err = try {
      ignore(@eventing_bridge.FailureLimit::parse(bad))
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(NonPositive(value~)) else {
      fail("expected NonPositive for \{bad}")
    }
    assert_eq(value, bad)
    assert_true(err.unwrap().message().contains(bad.to_string()))
  }
  let limit_one = @eventing_bridge.FailureLimit::parse(1)
  assert_eq(limit_one.to_int(), 1)
  assert_eq(limit_one.to_string(), "1")
  let limit_two = @eventing_bridge.FailureLimit::parse(2)
  assert_true(limit_one < limit_two)
  let backoff = @eventing_bridge.BackoffPolicy::new(
    initial_delay=@lander_core.TimeLimit::millis(100),
    max_delay=@lander_core.TimeLimit::millis(500),
    multiplier=2,
  )
  let stop_after_one = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=limit_one,
    backoff~,
  )
  assert_eq(
    stop_after_one.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::first(),
    ),
    @eventing_bridge.FailureDecision::Stop,
  )
  let stop_after_two = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=limit_two,
    backoff~,
  )
  assert_eq(
    stop_after_two.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(1),
    ),
    @eventing_bridge.FailureDecision::Retry(
      delay=@lander_core.TimeLimit::millis(100),
    ),
  )
  assert_eq(
    stop_after_two.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(2),
    ),
    @eventing_bridge.FailureDecision::Stop,
  )
  assert_eq(
    stop_after_two.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(3),
    ),
    @eventing_bridge.FailureDecision::Stop,
  )
  let retry_forever = @eventing_bridge.FailurePolicy::RetryForever(backoff)
  assert_eq(
    retry_forever.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(1),
    ),
    @eventing_bridge.FailureDecision::Retry(
      delay=@lander_core.TimeLimit::millis(100),
    ),
  )
  assert_eq(
    retry_forever.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(2),
    ),
    @eventing_bridge.FailureDecision::Retry(
      delay=@lander_core.TimeLimit::millis(200),
    ),
  )
  assert_eq(
    retry_forever.decide(
      consecutive_failures=@eventing_bridge.AttemptCount::parse(100),
    ),
    @eventing_bridge.FailureDecision::Retry(
      delay=@lander_core.TimeLimit::millis(500),
    ),
  )
}
