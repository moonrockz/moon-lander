///|
fn main raise {
  let attempt1 = @eventing_bridge.AttemptCount::first()
  let attempt2 = attempt1.next()
  let policy = @eventing_bridge.BackoffPolicy::new(
    initial_delay=@lander_core.TimeLimit::millis(50),
    max_delay=@lander_core.TimeLimit::millis(200),
    multiplier=2,
  )
  assert_eq(
    policy.delay_for_attempt(attempt2),
    @lander_core.TimeLimit::millis(100),
  )
  let limit = @eventing_bridge.FailureLimit::parse(2)
  let failure_policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=limit,
    backoff=policy,
  )
  assert_eq(
    failure_policy.decide(consecutive_failures=attempt2),
    @eventing_bridge.FailureDecision::Stop,
  )
  let clock = @eventing_bridge.clock_from_epoch_millis(() => -10L)
  assert_eq(clock.now().epoch_millis(), 0L)
  let memory = @logging.MemoryLogger::new()
  let _ = @eventing_bridge.EventingObserver::from_logger(memory)
  println("ok")
}
