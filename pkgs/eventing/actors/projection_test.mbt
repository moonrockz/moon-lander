///|
struct FaultyReadEventStore {
  inner : @eventing_mem.InMemoryEventStore
  read_all_calls : Ref[Int32]
  fail_on_call : Ref[(Int32) -> @eventing.EventStoreError?]
}

///|
fn FaultyReadEventStore::new() -> FaultyReadEventStore {
  {
    inner: @eventing_mem.InMemoryEventStore(
      clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
    ),
    read_all_calls: Ref(0),
    fail_on_call: Ref(_ => None),
  }
}

///|
impl @eventing.EventStore for FaultyReadEventStore with fn append(
  self,
  stream_id,
  expected,
  events,
  stream_type~,
) {
  self.inner.append_sync(stream_id, expected, events, stream_type?)
}

///|
impl @eventing.EventStore for FaultyReadEventStore with fn read_stream(
  self,
  stream_id,
  options~,
) {
  self.inner.read_stream_sync(stream_id, options~)
}

///|
impl @eventing.EventStore for FaultyReadEventStore with fn read_all(
  self,
  options~,
) {
  self.read_all_calls.val += 1
  if (self.fail_on_call.val)(self.read_all_calls.val) is Some(err) {
    raise err
  }
  self.inner.read_all_sync(options~)
}

///|
impl @eventing.EventStore for FaultyReadEventStore with fn stream_version(
  self,
  stream_id,
) {
  self.inner.stream_version_sync(stream_id)
}

///|
fn append_order_event(
  store : @eventing_mem.InMemoryEventStore,
  stream_id : String,
  event_id : String,
  event : OrderEvent,
  metadata~ : @eventing.EventMetadata = @eventing.EventMetadata::empty(),
) -> Unit raise {
  let sid = @eventing.StreamId(stream_id)
  let encoded = order_codec().encode(event)
  ignore(
    store.append_sync(sid, @eventing.ExpectedVersion::Any, [
      encoded.to_proposed_event(event_id=@eventing.EventId(event_id), metadata~),
    ]),
  )
}

///|
async test "ACT-2: scheduled polling under TestClock honors SingleBatch and DrainAll" {
  let store = FaultyReadEventStore::new()
  append_order_event(store.inner, "o-1", "e-1", Placed(1))
  append_order_event(store.inner, "o-1", "e-2", ItemsAdded(2))
  append_order_event(store.inner, "o-1", "e-3", ItemsAdded(3))

  let clock = @actors_rt.TestClock::new()
  let hundred_ms = @lander_core.TimeLimit::millis(100)

  // 1. SingleBatch processes one batch_size=1 event per poll interval.
  let seen_single : Array[OrderEvent] = []
  let checkpoints_single = @eventing_mem.InMemoryCheckpointStore()
  let runner_single = @eventing.CatchUpRunner(
    store~,
    checkpoints=checkpoints_single,
    projection_name=@eventing.ProjectionName("proj-single"),
    batch_size=@eventing.BatchSize(1),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(batch => {
      for ev in batch {
        seen_single.push(ev.data())
      }
    }),
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner_single,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(hundred_ms)
        .with_catch_up_mode(@eventing_actors.CatchUpMode::SingleBatch)
        .with_poll_on_start(false),
    )
    assert_eq(proj.status().total_events_processed().to_int(), 0)
    clock.advance(hundred_ms)
    assert_eq(proj.status().total_events_processed().to_int(), 1)
    assert_eq(proj.status().last_batch_events().to_int(), 1)
    clock.advance(hundred_ms)
    assert_eq(proj.status().total_events_processed().to_int(), 2)
    clock.advance(hundred_ms)
    let st = proj.status()
    assert_eq(st.total_events_processed().to_int(), 3)
    assert_eq(st.last_position(), Some(@eventing.GlobalPosition(3L)))
    assert_eq(st.state(), @eventing_actors.ProjectionActorState::Running)
    assert_eq(st.consecutive_failures(), None)
    assert_eq(st.last_error(), None)
    proj.stop()
    let final_st = proj.join()
    assert_eq(
      final_st.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
      ),
    )
  })
  assert_eq(seen_single, [Placed(1), ItemsAdded(2), ItemsAdded(3)])

  // 2. DrainAll drains all three single-event batches on the first tick.
  let seen_drain : Array[OrderEvent] = []
  let checkpoints_drain = @eventing_mem.InMemoryCheckpointStore()
  let runner_drain = @eventing.CatchUpRunner(
    store~,
    checkpoints=checkpoints_drain,
    projection_name=@eventing.ProjectionName("proj-drain"),
    batch_size=@eventing.BatchSize(1),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(batch => {
      for ev in batch {
        seen_drain.push(ev.data())
      }
    }),
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner_drain,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(hundred_ms)
        .with_catch_up_mode(@eventing_actors.CatchUpMode::DrainAll)
        .with_poll_on_start(false),
    )
    clock.advance(hundred_ms)
    assert_eq(proj.status().total_events_processed().to_int(), 3)
    assert_eq(proj.status().last_batch_events().to_int(), 3)
    proj.stop()
    ignore(proj.join())
  })
  assert_eq(seen_drain, [Placed(1), ItemsAdded(2), ItemsAdded(3)])
}

///|
async test "ACT-2: immediate wake processes new events without waiting for poll timer" {
  let store = FaultyReadEventStore::new()
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let seen : Array[OrderEvent] = []
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=@eventing.ProjectionName("proj-wake"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(batch => {
      for ev in batch {
        seen.push(ev.data())
      }
    }),
  )
  let clock = @actors_rt.TestClock::new()
  let long_poll = @lander_core.TimeLimit::seconds(60)
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(long_poll)
        .with_poll_on_start(false),
    )
    assert_eq(proj.status().total_events_processed().to_int(), 0)
    // Append events while the 60-second poll timer has not fired.
    append_order_event(store.inner, "o-w", "ew-1", Placed(9))
    append_order_event(store.inner, "o-w", "ew-2", Confirmed)
    assert_eq(proj.wake(), @actors_policy.Admission::Accepted)
    // Status ask is FIFO behind Wake, so no sleep or clock advance is needed.
    let st = proj.status()
    assert_eq(st.total_events_processed().to_int(), 2)
    assert_eq(st.last_position(), Some(@eventing.GlobalPosition(2L)))
    proj.stop()
    ignore(proj.join())
  })
  assert_eq(seen, [Placed(9), Confirmed])
}

///|
async test "ACT-2: exponential backoff progresses under TestClock and resets on recovery" {
  let store = FaultyReadEventStore::new()
  append_order_event(store.inner, "o-b", "eb-1", Placed(42))
  // Fail attempts 1 and 2, succeed on 3, fail again on 4 to verify reset to 1.
  store.fail_on_call.val = call => {
    if call == 1 || call == 2 || call == 4 {
      Some(@eventing.EventStoreError::StorageError(reason="transient"))
    } else {
      None
    }
  }
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=@eventing.ProjectionName("proj-backoff"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(_ => ()),
  )
  let backoff = @eventing_bridge.BackoffPolicy::new(
    initial_delay=@lander_core.TimeLimit::millis(100),
    max_delay=@lander_core.TimeLimit::millis(500),
    multiplier=2,
  )
  let clock = @actors_rt.TestClock::new()
  let first = @eventing_bridge.AttemptCount::first()
  let second = first.next()

  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(10))
        .with_failure_policy(
          @eventing_bridge.FailurePolicy::RetryForever(backoff),
        )
        .with_poll_on_start(false),
    )

    // Attempt 1 fails -> BackingOff(1), scheduled for 100ms.
    ignore(proj.wake())
    let s1 = proj.status()
    assert_eq(
      s1.state(),
      @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
    )
    assert_eq(s1.consecutive_failures(), Some(first))
    assert_eq(
      s1.last_error(),
      Some(@eventing_bridge.EventStoreErrorKind::Storage),
    )
    assert_eq(store.read_all_calls.val, 1)

    // Wake while BackingOff does not bypass BackoffTimer or bump failure count.
    ignore(proj.wake())
    let s1_after_wake = proj.status()
    assert_eq(store.read_all_calls.val, 1)
    assert_eq(
      s1_after_wake.state(),
      @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
    )

    // 99ms is before the 100ms backoff expires.
    clock.advance(@lander_core.TimeLimit::millis(99))
    assert_eq(store.read_all_calls.val, 1)

    // +1ms triggers attempt 2 -> fails -> BackingOff(2), scheduled for 200ms.
    clock.advance(@lander_core.TimeLimit::millis(1))
    let s2 = proj.status()
    assert_eq(store.read_all_calls.val, 2)
    assert_eq(
      s2.state(),
      @eventing_actors.ProjectionActorState::BackingOff(attempt=second),
    )
    assert_eq(s2.consecutive_failures(), Some(second))

    // 199ms is before the 200ms exponential delay expires.
    clock.advance(@lander_core.TimeLimit::millis(199))
    assert_eq(store.read_all_calls.val, 2)

    // +1ms triggers attempt 3 -> succeeds -> resets to Running.
    clock.advance(@lander_core.TimeLimit::millis(1))
    let s3 = proj.status()
    assert_eq(store.read_all_calls.val, 3)
    assert_eq(s3.state(), @eventing_actors.ProjectionActorState::Running)
    assert_eq(s3.consecutive_failures(), None)
    assert_eq(s3.last_error(), None)
    assert_eq(s3.total_events_processed().to_int(), 1)

    // A later failure starts back at attempt 1, proving recovery reset.
    ignore(proj.wake())
    let s4 = proj.status()
    assert_eq(store.read_all_calls.val, 4)
    assert_eq(
      s4.state(),
      @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
    )

    // Graceful stop while backing off cancels the pending BackoffTimer.
    proj.stop()
    ignore(proj.join())
    clock.advance(@lander_core.TimeLimit::seconds(60))
    assert_eq(store.read_all_calls.val, 4)
  })
}

///|
async test "ACT-2: FailureLimit stops projection actor, emits telemetry, and calls on_failure" {
  let store = FaultyReadEventStore::new()
  store.fail_on_call.val = _ => {
    Some(@eventing.EventStoreError::StorageError(reason="offline"))
  }
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let proj_name = @eventing.ProjectionName("proj-limit")
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=proj_name,
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(_ => ()),
  )
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  let callback_errors : Array[@eventing.EventStoreError] = []
  let delay = @lander_core.TimeLimit::millis(50)
  let policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(2),
    backoff=@eventing_bridge.BackoffPolicy::fixed(delay),
  )
  let clock = @actors_rt.TestClock::new()
  let first = @eventing_bridge.AttemptCount::first()
  let second = first.next()

  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_failure_policy(policy)
        .with_poll_on_start(true),
      observer~,
      on_failure=err => callback_errors.push(err),
    )
    // Startup poll is failure 1 -> BackingOff(1).
    assert_eq(
      proj.status().state(),
      @eventing_actors.ProjectionActorState::BackingOff(attempt=first),
    )
    // Backoff fires failure 2 -> hits FailureLimit(2) -> stops cleanly.
    clock.advance(delay)
    let final_status = proj.join()
    assert_eq(
      final_status.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::Failed(
          @eventing_bridge.EventStoreErrorKind::Storage,
        ),
      ),
    )
    assert_eq(
      final_status.last_error(),
      Some(@eventing_bridge.EventStoreErrorKind::Storage),
    )
  })
  assert_eq(callback_errors, [
    @eventing.EventStoreError::StorageError(reason="offline"),
  ])
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::BatchFailed(
      projection=proj_name,
      error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
      consecutive_failures=first,
    ),
    @eventing_bridge.EventingTelemetryEvent::BatchFailed(
      projection=proj_name,
      error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
      consecutive_failures=second,
    ),
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection=proj_name,
      reason=@eventing_bridge.ProjectionStopReason::Failed(
        @eventing_bridge.EventStoreErrorKind::Storage,
      ),
    ),
  ])
}

///|
async test "ACT-2: CodecFailurePolicy StopImmediately vs FollowFailurePolicy" {
  let store = FaultyReadEventStore::new()
  // Append an event with an unknown event type so decoding raises CodecError.
  ignore(
    store.inner.append_sync(
      @eventing.StreamId("bad-stream"),
      @eventing.ExpectedVersion::NoStream,
      [
        @eventing.ProposedEvent(
          event_id=@eventing.EventId("bad-1"),
          event_type=@eventing.EventType("order.unknown"),
          payload=@eventing.Payload::Json(@json.Json::string("corrupt")),
        ),
      ],
    ),
  )

  let clock = @actors_rt.TestClock::new()
  let delay = @lander_core.TimeLimit::millis(50)

  // 1. StopImmediately stops on the first codec error even with RetryForever.
  let stop_callbacks : Array[@eventing.EventStoreError] = []
  let runner1 = @eventing.CatchUpRunner(
    store~,
    checkpoints=@eventing_mem.InMemoryCheckpointStore(),
    projection_name=@eventing.ProjectionName("proj-codec-stop"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(_ => ()),
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner1,
      options=@eventing_actors.ProjectionOptions::default()
        .with_failure_policy(
          @eventing_bridge.FailurePolicy::RetryForever(
            @eventing_bridge.BackoffPolicy::fixed(delay),
          ),
        )
        .with_codec_failure_policy(
          @eventing_actors.CodecFailurePolicy::StopImmediately,
        )
        .with_poll_on_start(true),
      on_failure=err => stop_callbacks.push(err),
    )
    let final_st = proj.join()
    assert_eq(
      final_st.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::Failed(
          @eventing_bridge.EventStoreErrorKind::Codec,
        ),
      ),
    )
  })
  assert_eq(store.read_all_calls.val, 1)
  assert_eq(stop_callbacks.length(), 1)

  // 2. FollowFailurePolicy retries according to FailurePolicy.
  store.read_all_calls.val = 0
  let runner2 = @eventing.CatchUpRunner(
    store~,
    checkpoints=@eventing_mem.InMemoryCheckpointStore(),
    projection_name=@eventing.ProjectionName("proj-codec-retry"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(_ => ()),
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner2,
      options=@eventing_actors.ProjectionOptions::default()
        .with_failure_policy(
          @eventing_bridge.FailurePolicy::StopAfter(
            max_failures=@eventing_bridge.FailureLimit::parse(2),
            backoff=@eventing_bridge.BackoffPolicy::fixed(delay),
          ),
        )
        .with_codec_failure_policy(
          @eventing_actors.CodecFailurePolicy::FollowFailurePolicy,
        )
        .with_poll_on_start(true),
    )
    assert_eq(
      proj.status().state(),
      @eventing_actors.ProjectionActorState::BackingOff(
        attempt=@eventing_bridge.AttemptCount::first(),
      ),
    )
    clock.advance(delay)
    let final_st = proj.join()
    assert_eq(
      final_st.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::Failed(
          @eventing_bridge.EventStoreErrorKind::Codec,
        ),
      ),
    )
  })
  assert_eq(store.read_all_calls.val, 2)
}

///|
async test "ACT-2: graceful stop cancels timers, drains in-flight batch, and replies before exiting" {
  let store = FaultyReadEventStore::new()
  append_order_event(store.inner, "o-stop", "es-1", Placed(5))
  append_order_event(store.inner, "o-stop", "es-2", Confirmed)

  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let proj_name = @eventing.ProjectionName("proj-graceful")
  let batch_started : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let release_batch : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let processed : Array[OrderEvent] = []
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })

  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=proj_name,
    batch_size=@eventing.BatchSize(1),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(batch => {
      batch_started.put(()) catch {
        err => raise @eventing.EventStoreError::StorageError(reason="\{err}")
      }
      release_batch.get() catch {
        err => raise @eventing.EventStoreError::StorageError(reason="\{err}")
      }
      for ev in batch {
        processed.push(ev.data())
      }
    }),
  )
  let clock = @actors_rt.TestClock::new()
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::millis(100))
        .with_catch_up_mode(@eventing_actors.CatchUpMode::DrainAll)
        .with_poll_on_start(true),
      observer~,
    )
    // Wait until the handler is actively running inside the first batch.
    batch_started.get()
    assert_eq(checkpoints.load_sync(proj_name), None)

    let calls_before_stop = store.read_all_calls.val
    // Queue a Wake before Stop while batch 1 is in flight; Stop must skip the
    // queued Wake rather than starting batch 2 before replying.
    ignore(proj.wake())
    @aio.with_task_group(group => {
      let stopping = group.spawn(() => proj.stop())
      // Wait until both Wake and Stop are admitted to the mailbox before
      // releasing batch 1.
      while proj.to_ref().actor_ref().queued_count() < 2 {
        @aio.pause()
      }
      // Release the in-flight batch so it finishes and commits its checkpoint,
      // stopping before batch 2 even under DrainAll with a queued Wake.
      release_batch.put(())
      stopping.wait()
    })
    let final_st = proj.join()
    assert_eq(
      final_st.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
      ),
    )
    assert_eq(final_st.total_events_processed().to_int(), 1)
    assert_eq(
      checkpoints.load_sync(proj_name),
      Some(@eventing.GlobalPosition(1L)),
    )

    // Advance the clock far past the poll interval to confirm timers were cancelled.
    clock.advance(@lander_core.TimeLimit::seconds(60))
    assert_eq(store.read_all_calls.val, calls_before_stop)
  })
  assert_eq(processed, [Placed(5)])
  assert_eq(
    telemetry.last(),
    Some(
      @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
        projection=proj_name,
        reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
      ),
    ),
  )
}

///|
async test "ACT-2: drain transitions ProjectionStatus to Stopped and records ProjectionStopped" {
  let store = FaultyReadEventStore::new()
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let proj_name = @eventing.ProjectionName("proj-drain-stop")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=proj_name,
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=@eventing.ProjectionHandler(_ => ()),
  )
  let clock = @actors_rt.TestClock::new()
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::millis(100))
        .with_poll_on_start(false),
      observer~,
    )
    proj.drain()
    let final_st = proj.join()
    assert_eq(
      final_st.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
      ),
    )
    clock.advance(@lander_core.TimeLimit::seconds(60))
    assert_eq(store.read_all_calls.val, 0)
  })
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection=proj_name,
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  ])
}

///|
#derive(Eq, Debug)
enum FulfillmentCommand {
  ReserveStock(Int32)
  SendReceipt(Int32)
  AdjustStock(Int32)
}

///|
async test "ACT-2: reactor_projection_handler and reactor_subject_projection_handler propagate causal metadata" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let corr = @eventing.CorrelationId("corr-order-99")
  append_order_event(
    store,
    "o-r",
    "evt-placed-1",
    Placed(3),
    metadata=@eventing.EventMetadata(correlation_id=corr),
  )
  // Confirmed produces zero reactor commands (must stay silent).
  append_order_event(
    store,
    "o-r",
    "evt-confirmed-2",
    Confirmed,
    metadata=@eventing.EventMetadata(correlation_id=corr),
  )
  // Event without correlation_id still sets causation_id from event_id.
  append_order_event(store, "o-r", "evt-added-3", ItemsAdded(2))

  let reactor : @eventing.Reactor[OrderEvent, FulfillmentCommand] = @eventing.Reactor(react=event => {
      match event {
        Placed(qty) => [ReserveStock(qty), SendReceipt(qty)]
        ItemsAdded(delta) => [AdjustStock(delta)]
        Confirmed => []
      }
    },
  )

  // 1. Async dispatcher handler inside CatchUpRunner / ProjectionActor.
  let dispatched : Array[(FulfillmentCommand, @eventing.EventMetadata)] = []
  let handler = @eventing_actors.reactor_projection_handler(reactor, (
    command,
    metadata,
  ) => dispatched.push((command, metadata)))
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints=@eventing_mem.InMemoryCheckpointStore(),
    projection_name=@eventing.ProjectionName("reactor-dispatch"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler~,
  )
  let clock = @actors_rt.TestClock::new()
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default().with_poll_on_start(
        true,
      ),
    )
    assert_eq(proj.status().total_events_processed().to_int(), 3)
    proj.stop()
    ignore(proj.join())
  })
  assert_eq(dispatched, [
    (
      ReserveStock(3),
      @eventing.EventMetadata(
        correlation_id=corr,
        causation_id=@eventing.CausationId("evt-placed-1"),
      ),
    ),
    (
      SendReceipt(3),
      @eventing.EventMetadata(
        correlation_id=corr,
        causation_id=@eventing.CausationId("evt-placed-1"),
      ),
    ),
    (
      AdjustStock(2),
      @eventing.EventMetadata(causation_id=@eventing.CausationId("evt-added-3")),
    ),
  ])

  // 2. Actor Subject handler delivers mapped messages in order and reports closed Subject as StorageError.
  let inbox : @aqueue.Queue[(FulfillmentCommand, @eventing.EventMetadata)] = @aqueue.Queue(
    kind=Unbounded,
  )
  let subject_handler = @eventing_actors.reactor_subject_projection_handler(
    reactor,
    @actors_rt.Subject::from_queue(inbox),
    (command, metadata) => (command, metadata),
  )
  let subject_runner = @eventing.CatchUpRunner(
    store~,
    checkpoints=@eventing_mem.InMemoryCheckpointStore(),
    projection_name=@eventing.ProjectionName("reactor-subject"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=subject_handler,
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      subject_runner,
      options=@eventing_actors.ProjectionOptions::default().with_poll_on_start(
        true,
      ),
    )
    assert_eq(proj.status().total_events_processed().to_int(), 3)
    proj.stop()
    ignore(proj.join())
  })
  let received_via_subject = [inbox.get(), inbox.get(), inbox.get()]
  assert_eq(received_via_subject, dispatched)
  assert_true(inbox.try_get() is None)

  // Closed target Subject raises StorageError so FailureLimit stops the projection cleanly.
  inbox.close()
  let closed_runner = @eventing.CatchUpRunner(
    store~,
    checkpoints=@eventing_mem.InMemoryCheckpointStore(),
    projection_name=@eventing.ProjectionName("reactor-subject-closed"),
    batch_size=@eventing.BatchSize(10),
    codec=order_codec(),
    handler=subject_handler,
  )
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      closed_runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_failure_policy(
          @eventing_bridge.FailurePolicy::StopAfter(
            max_failures=@eventing_bridge.FailureLimit::parse(1),
            backoff=@eventing_bridge.BackoffPolicy::fixed(
              @lander_core.TimeLimit::millis(10),
            ),
          ),
        )
        .with_poll_on_start(true),
    )
    let stopped = proj.join()
    assert_eq(
      stopped.state(),
      @eventing_actors.ProjectionActorState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::Failed(
          @eventing_bridge.EventStoreErrorKind::Storage,
        ),
      ),
    )
  })
}
