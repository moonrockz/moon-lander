///|
test "ProjectionOptions builders are immutable and preserve defaults" {
  let defaults = @eventing_actors.ProjectionOptions::default()
  let ten_ms = @lander_core.TimeLimit::millis(10)
  let hundred_ms = @lander_core.TimeLimit::millis(100)
  let backoff = @eventing_bridge.BackoffPolicy::new(
    initial_delay=ten_ms,
    max_delay=hundred_ms,
    multiplier=2,
  )
  let limit = @eventing_bridge.FailureLimit::parse(3)
  let policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=limit,
    backoff~,
  )
  let custom = defaults
    .with_poll_interval(ten_ms)
    .with_catch_up_mode(@eventing_actors.CatchUpMode::SingleBatch)
    .with_failure_policy(policy)
    .with_codec_failure_policy(
      @eventing_actors.CodecFailurePolicy::FollowFailurePolicy,
    )
    .with_poll_on_start(false)

  // Original defaults stay unchanged.
  assert_eq(defaults.poll_interval(), @lander_core.TimeLimit::seconds(1))
  assert_eq(defaults.catch_up_mode(), @eventing_actors.CatchUpMode::DrainAll)
  assert_eq(
    defaults.codec_failure_policy(),
    @eventing_actors.CodecFailurePolicy::StopImmediately,
  )
  assert_true(defaults.poll_on_start())

  // Derived options carry each updated value.
  assert_eq(custom.poll_interval(), ten_ms)
  assert_eq(custom.catch_up_mode(), @eventing_actors.CatchUpMode::SingleBatch)
  assert_eq(custom.failure_policy(), policy)
  assert_eq(
    custom.codec_failure_policy(),
    @eventing_actors.CodecFailurePolicy::FollowFailurePolicy,
  )
  assert_false(custom.poll_on_start())
}

///|
test "SnapshotConfig exposes its configured SnapshotPolicy" {
  let store = @eventing_mem.InMemorySnapshotStore()
  let codec : @eventing.SnapshotCodec[Int32] = @eventing.SnapshotCodec(
    encode=n => @eventing.Payload::Json(@json.Json::number(n.to_double())),
    decode=_ => 0,
  )
  let ro = @eventing_actors.SnapshotConfig::read_only(store~, codec~)
  assert_eq(ro.policy(), @eventing.SnapshotPolicy::never())

  let every_two = @eventing.SnapshotPolicy::every(2)
  let rw = @eventing_actors.SnapshotConfig::new(
    store~,
    codec~,
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
    policy=every_two,
  )
  assert_eq(rw.policy(), every_two)
}

///|
test "actor bridge enums support equality and debug formatting" {
  assert_eq(
    @eventing_actors.TerminalBehavior::KeepAlive,
    @eventing_actors.TerminalBehavior::KeepAlive,
  )
  assert_not_eq(
    @eventing_actors.TerminalBehavior::KeepAlive,
    @eventing_actors.TerminalBehavior::StopAfterReply,
  )
  assert_not_eq(
    @eventing_actors.CatchUpMode::SingleBatch,
    @eventing_actors.CatchUpMode::DrainAll,
  )
  assert_not_eq(
    @eventing_actors.CodecFailurePolicy::StopImmediately,
    @eventing_actors.CodecFailurePolicy::FollowFailurePolicy,
  )
  let first = @eventing_bridge.AttemptCount::first()
  assert_eq(
    @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
    @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
  )
  assert_not_eq(
    @eventing_actors.ProjectionActorState::Running,
    @eventing_actors.ProjectionActorState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
}

///|
test "MaxPendingPerStream and MaxConcurrentStarts validate positive bounds" {
  assert_eq(@eventing_actors.MaxPendingPerStream::parse(1).to_int(), 1)
  assert_eq(@eventing_actors.MaxPendingPerStream::default().to_int(), 64)
  assert_eq(@eventing_actors.MaxConcurrentStarts::parse(1).to_int(), 1)
  assert_eq(@eventing_actors.MaxConcurrentStarts::default().to_int(), 16)

  let zero_pending : Result[
    @eventing_actors.MaxPendingPerStream,
    @eventing_actors.EntityLimitError,
  ] = Ok(@eventing_actors.MaxPendingPerStream::parse(0)) catch {
    err => Err(err)
  }
  assert_true(
    zero_pending
    is Err(@eventing_actors.EntityLimitError::NonPositivePendingLimit(value=0)),
  )

  let neg_pending : Result[
    @eventing_actors.MaxPendingPerStream,
    @eventing_actors.EntityLimitError,
  ] = Ok(@eventing_actors.MaxPendingPerStream::parse(-3)) catch {
    err => Err(err)
  }
  assert_true(
    neg_pending
    is Err(@eventing_actors.EntityLimitError::NonPositivePendingLimit(value=-3)),
  )

  let zero_starts : Result[
    @eventing_actors.MaxConcurrentStarts,
    @eventing_actors.EntityLimitError,
  ] = Ok(@eventing_actors.MaxConcurrentStarts::parse(0)) catch {
    err => Err(err)
  }
  assert_true(
    zero_starts
    is Err(
      @eventing_actors.EntityLimitError::NonPositiveConcurrentStarts(value=0),
    ),
  )

  let neg_starts : Result[
    @eventing_actors.MaxConcurrentStarts,
    @eventing_actors.EntityLimitError,
  ] = Ok(@eventing_actors.MaxConcurrentStarts::parse(-1)) catch {
    err => Err(err)
  }
  assert_true(
    neg_starts
    is Err(
      @eventing_actors.EntityLimitError::NonPositiveConcurrentStarts(value=-1),
    ),
  )
}

///|
test "EntityManagerOptions builders are immutable and preserve defaults" {
  let defaults = @eventing_actors.EntityManagerOptions::default()
  let pending = @eventing_actors.MaxPendingPerStream::parse(4)
  let starts = @eventing_actors.MaxConcurrentStarts::parse(2)
  let idle_delay = @lander_core.TimeLimit::seconds(10)
  let cleanup = @lander_core.TimeLimit::seconds(2)
  let custom = defaults
    .with_max_pending_per_stream(pending)
    .with_max_concurrent_starts(starts)
    .with_idle_policy(@eventing_actors.IdlePolicy::RetireAfter(idle_delay))
    .with_cleanup_limit(cleanup)

  assert_eq(defaults.max_pending_per_stream().to_int(), 64)
  assert_eq(defaults.max_concurrent_starts().to_int(), 16)
  assert_eq(defaults.idle_policy(), @eventing_actors.IdlePolicy::KeepAlive)
  assert_eq(defaults.cleanup_limit(), @lander_core.TimeLimit::seconds(5))

  assert_eq(custom.max_pending_per_stream(), pending)
  assert_eq(custom.max_concurrent_starts(), starts)
  assert_eq(
    custom.idle_policy(),
    @eventing_actors.IdlePolicy::RetireAfter(idle_delay),
  )
  assert_eq(custom.cleanup_limit(), cleanup)
}
