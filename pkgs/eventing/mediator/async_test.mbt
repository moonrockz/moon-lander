///|
struct RequestContext {
  correlation_id : @eventing.CorrelationId
}

///|
#derive(Debug)
suberror AsyncSubscriberError {
  HandlerFailed(String)
}

///|
struct FailingEventStore {
  error : @eventing.EventStoreError
}

///|
impl @eventing.EventStore for FailingEventStore with fn append(
  self,
  _stream_id,
  _expected,
  _events,
  stream_type~,
) {
  ignore(stream_type)
  raise self.error
}

///|
impl @eventing.EventStore for FailingEventStore with fn read_stream(
  self,
  _stream_id,
  options~,
) {
  ignore(options)
  raise self.error
}

///|
impl @eventing.EventStore for FailingEventStore with fn read_all(self, options~) {
  ignore(options)
  raise self.error
}

///|
impl @eventing.EventStore for FailingEventStore with fn stream_version(
  self,
  _stream_id,
) {
  raise self.error
}

///|
fn make_order_env() -> (
  @eventing_memory.InMemoryEventStore,
  @eventing.DeciderRunner[OrderCommand, OrderState, OrderEvent, OrderRejection],
) raise {
  let clock = @eventing_testing.FakeClock(initial=@eventing.Timestamp::zero())
  let store = @eventing_memory.InMemoryEventStore(clock=clock.clock())
  let ids = @eventing_testing.SequentialIdGenerator(prefix="ord")
  let runner = @eventing.DeciderRunner(
    store~,
    decider=order_decider(),
    codec=order_codec(),
    id_generator=ids.id_generator(),
    stream_type=@eventing.StreamType("order"),
  )
  (store, runner)
}

///|
#derive(Eq, @debug.Debug)
enum FulfillmentCommand {
  ReserveInventory(order_id~ : String, item~ : String)
  SchedulePacking(order_id~ : String)
}

///|
#derive(Eq, @debug.Debug)
enum FulfillmentEvent {
  InventoryReserved(item~ : String)
  PackingScheduled
}

///|
#derive(Eq, @debug.Debug)
enum FulfillmentState {
  Pending
  Prepared(steps~ : Array[String])
}

///|
fn fulfillment_decider() -> @eventing.Decider[
  FulfillmentCommand,
  FulfillmentState,
  FulfillmentEvent,
  Unit,
] {
  @eventing.Decider(
    initial=Pending,
    decide=(cmd, _state) => {
      match cmd {
        ReserveInventory(item~, ..) => Ok([InventoryReserved(item~)])
        SchedulePacking(..) => Ok([PackingScheduled])
      }
    },
    evolve=(state, event) => {
      let next = match state {
        Pending => []
        Prepared(steps~) => steps.copy()
      }
      match event {
        InventoryReserved(item~) => next.push("reserve:\{item}")
        PackingScheduled => next.push("pack")
      }
      Prepared(steps=next)
    },
  )
}

///|
fn fulfillment_codec() -> @eventing.EventCodec[FulfillmentEvent] {
  @eventing.EventCodec(
    encode=event => {
      match event {
        InventoryReserved(item~) =>
          @eventing.EncodedEvent(
            event_type=@eventing.EventType("fulfillment.reserved") catch {
              _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
            },
            payload=@eventing.Payload::Json(@json.Json::string(item)),
          )
        PackingScheduled =>
          @eventing.EncodedEvent(
            event_type=@eventing.EventType("fulfillment.packed") catch {
              _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
            },
            payload=@eventing.Payload::Json(@json.Json::null()),
          )
      }
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("fulfillment.reserved", Json(String(item))) => InventoryReserved(item~)
        ("fulfillment.packed", Json(_)) => PackingScheduled
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
async test "decider_sender persists Accepted, handles NoOp and Rejected, and emits telemetry" {
  let (store, runner) = make_order_env()
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let published_count = Ref(0)
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      _,
    ) => published_count.val += 1,
  )
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(topic),
    observer=@eventing_bridge.EventingObserver::new(ev => telemetry.push(ev)),
  )
  let stream_id = @eventing.StreamId("order-10")
  let stream_type = Some(@eventing.StreamType("order"))
  // Accepted emits 2 events and publishes both.
  let accepted = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="lamp", extras=["bulb"]),
    ),
  )
  guard accepted is Accepted(state~, events~) else { fail("expected Accepted") }
  assert_eq(state, Open(items=["lamp", "bulb"]))
  assert_eq(events.length(), 2)
  assert_eq(store.read_stream_sync(stream_id).length(), 2)
  assert_eq(published_count.val, 2)
  // NoOp does not publish.
  let noop = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::CheckStatus,
    ),
  )
  assert_eq(noop, NoOp(state=Open(items=["lamp", "bulb"])))
  assert_eq(published_count.val, 2)
  // Rejected does not publish.
  let rejected = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="dup", extras=[]),
    ),
  )
  assert_eq(rejected, Rejected(rejection=OrderRejection::AlreadyPlaced))
  assert_eq(published_count.val, 2)
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type~,
      outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
      emitted_count=@eventing_bridge.EventCount::parse(2),
    ),
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type~,
      outcome=@eventing_bridge.CommandOutcomeKind::NoOp,
      emitted_count=@eventing_bridge.EventCount::zero(),
    ),
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type~,
      outcome=@eventing_bridge.CommandOutcomeKind::Rejected,
      emitted_count=@eventing_bridge.EventCount::zero(),
    ),
  ])
}

///|
async test "decider_sender propagates EventStoreError without publishing and records CommandFailed" {
  let stream_id = @eventing.StreamId("order-fail")
  let stream_type = @eventing.StreamType("order")
  let storage_err = @eventing.EventStoreError::StorageError(reason="disk full")
  let ids = @eventing_testing.SequentialIdGenerator(prefix="fail")
  let runner = @eventing.DeciderRunner(
    store={ error: storage_err, },
    decider=order_decider(),
    codec=order_codec(),
    id_generator=ids.id_generator(),
    stream_type~,
  )
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let published_count = Ref(0)
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      _,
    ) => published_count.val += 1,
  )
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(topic),
    observer=@eventing_bridge.EventingObserver::new(ev => telemetry.push(ev)),
  )
  let err = try {
    ignore(
      sender.send(
        (),
        @eventing_mediator.StreamCommand::new(
          stream_id~,
          command=OrderCommand::Place(item="desk", extras=[]),
        ),
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(@eventing.EventStoreError::StorageError(..)) else {
    fail("expected EventStoreError::StorageError")
  }
  assert_eq(published_count.val, 0)
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::CommandFailed(
      stream_id~,
      stream_type=Some(stream_type),
      error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
    ),
  ])
  // ConcurrencyConflict propagates unchanged and records Warning-level kind.
  let conflict_err = @eventing.EventStoreError::ConcurrencyConflict(
    stream_id~,
    expected=@eventing.ExpectedVersion::NoStream,
    actual=Some(@eventing.StreamVersion::first()),
  )
  let conflict_runner = @eventing.DeciderRunner(
    store={ error: conflict_err, },
    decider=order_decider(),
    codec=order_codec(),
    id_generator=ids.id_generator(),
    stream_type~,
  )
  let conflict_telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let conflict_sender = @eventing_mediator.decider_sender(
    conflict_runner,
    publish=@eventing_mediator.EventPublisher::per_event(topic),
    observer=@eventing_bridge.EventingObserver::new(ev => {
      conflict_telemetry.push(ev)
    }),
  )
  let conflict_caught = try {
    ignore(
      conflict_sender.send(
        (),
        @eventing_mediator.StreamCommand::new(
          stream_id~,
          command=OrderCommand::Place(item="desk", extras=[]),
        ),
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  guard conflict_caught
    is Some(@eventing.EventStoreError::ConcurrencyConflict(..)) else {
    fail("expected EventStoreError::ConcurrencyConflict")
  }
  assert_eq(published_count.val, 0)
  assert_eq(conflict_telemetry, [
    @eventing_bridge.EventingTelemetryEvent::CommandFailed(
      stream_id~,
      stream_type=Some(stream_type),
      error_kind=@eventing_bridge.EventStoreErrorKind::ConcurrencyConflict,
    ),
  ])
}

///|
async test "decider_sender extracts metadata from context and stores it on every event" {
  let (store, runner) = make_order_env()
  let sender = @eventing_mediator.decider_sender(runner, metadata=(
    ctx : RequestContext,
    cmd,
  ) => cmd.metadata().with_correlation_id(Some(ctx.correlation_id)))
  let stream_id = @eventing.StreamId("order-meta")
  let corr = @eventing.CorrelationId("corr-req-77")
  let cause = @eventing.CausationId("cause-api-1")
  let cmd = @eventing_mediator.StreamCommand::new(
    stream_id~,
    command=OrderCommand::Place(item="mug", extras=["lid"]),
    metadata=@eventing.EventMetadata(causation_id=cause),
  )
  let outcome = sender.send({ correlation_id: corr, }, cmd)
  assert_true(outcome.is_accepted())
  let stored = store.read_stream_sync(stream_id)
  assert_eq(stored.length(), 2)
  for ev in stored {
    assert_eq(ev.metadata().correlation_id(), Some(corr))
    assert_eq(ev.metadata().causation_id(), Some(cause))
  }
}

///|
async test "per_event sequential publication runs strictly after persistence in stream version order" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-post-commit")
  let observed : Array[(String, Int64, Int32, OrderEvent)] = []
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      stored : @eventing.StoredEvent[OrderEvent],
    ) => {
      let persisted_count = store.read_stream_sync(stream_id).length()
      observed.push(
        (
          "h1",
          stored.stream_version().to_int64(),
          persisted_count,
          stored.data(),
        ),
      )
    },
  ).add((_, stored) => {
    let persisted_count = store.read_stream_sync(stream_id).length()
    observed.push(
      ("h2", stored.stream_version().to_int64(), persisted_count, stored.data()),
    )
  })
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(
      topic,
      dispatch=@eventing_mediator.DispatchMode::Sequential,
    ),
  )
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="camera", extras=["lens", "bag"]),
    ),
  )
  assert_true(outcome.is_accepted())
  // Every handler sees all 3 persisted events already in the store and receives
  // events in strict stream version order (1, 2, 3), handlers in add order.
  assert_eq(observed, [
    ("h1", 1L, 3, Placed(item="camera")),
    ("h2", 1L, 3, Placed(item="camera")),
    ("h1", 2L, 3, ExtraAdded(extra="lens")),
    ("h2", 2L, 3, ExtraAdded(extra="lens")),
    ("h1", 3L, 3, ExtraAdded(extra="bag")),
    ("h2", 3L, 3, ExtraAdded(extra="bag")),
  ])
}

///|
async test "per_event concurrent dispatch overlaps handlers deterministically without sleeps" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-concurrent")
  let h1_started : @aqueue.Queue[Unit] = @aqueue.Queue(
    kind=@aqueue.Kind::Unbounded,
  )
  let release_h1 : @aqueue.Queue[Unit] = @aqueue.Queue(
    kind=@aqueue.Kind::Unbounded,
  )
  let trace : Array[String] = []
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      stored : @eventing.StoredEvent[OrderEvent],
    ) => {
      assert_eq(store.read_stream_sync(stream_id).length(), 1)
      trace.push("h1:start:\{stored.stream_version().to_int64()}")
      h1_started.put(())
      release_h1.get()
      trace.push("h1:end:\{stored.stream_version().to_int64()}")
    },
  ).add((_, stored) => {
    h1_started.get()
    trace.push("h2:ran:\{stored.stream_version().to_int64()}")
    release_h1.put(())
  })
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(
      topic,
      dispatch=@eventing_mediator.DispatchMode::Concurrent,
    ),
  )
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="bike", extras=[]),
    ),
  )
  assert_true(outcome.is_accepted())
  assert_eq(trace, ["h1:start:1", "h2:ran:1", "h1:end:1"])
}

///|
async test "batch publisher delivers full batch after persistence in sequential and concurrent modes" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-batch")
  let batches : Array[Array[OrderEvent]] = []
  let h1_started : @aqueue.Queue[Unit] = @aqueue.Queue(
    kind=@aqueue.Kind::Unbounded,
  )
  let release_h1 : @aqueue.Queue[Unit] = @aqueue.Queue(
    kind=@aqueue.Kind::Unbounded,
  )
  let batch_topic : @mediator_async.Topic[
    Unit,
    ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ] = @mediator_async.topic((
    _,
    batch : ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ) => {
    assert_eq(store.read_stream_sync(stream_id).length(), batch.length())
    h1_started.put(())
    release_h1.get()
    batches.push(batch.iter().map(ev => ev.data()).collect())
  }).add((_, batch) => {
    h1_started.get()
    batches.push(batch.iter().map(ev => ev.data()).collect())
    release_h1.put(())
  })
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::batch(
      batch_topic,
      dispatch=@eventing_mediator.DispatchMode::Concurrent,
    ),
  )
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="tent", extras=["stakes"]),
    ),
  )
  assert_true(outcome.is_accepted())
  assert_eq(batches, [
    [Placed(item="tent"), ExtraAdded(extra="stakes")],
    [Placed(item="tent"), ExtraAdded(extra="stakes")],
  ])
  // Sequential batch delivery preserves handler add order strictly after commit.
  let seq_stream = @eventing.StreamId("order-batch-seq")
  let seq_trace : Array[String] = []
  let seq_topic : @mediator_async.Topic[
    Unit,
    ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ] = @mediator_async.topic((
    _,
    batch : ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ) => {
    assert_eq(store.read_stream_sync(seq_stream).length(), batch.length())
    seq_trace.push("first:\{batch.length()}")
  }).add((_, batch) => seq_trace.push("second:\{batch.length()}"))
  let seq_sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::batch(
      seq_topic,
      dispatch=@eventing_mediator.DispatchMode::Sequential,
    ),
  )
  let seq_outcome = seq_sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id=seq_stream,
      command=OrderCommand::Place(item="lantern", extras=["batteries"]),
    ),
  )
  assert_true(seq_outcome.is_accepted())
  assert_eq(seq_trace, ["first:2", "second:2"])
}

///|
async test "PropagateError raises PostCommitPublishFailed with exact index after commit" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-prop-err")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let delivered : Array[Int64] = []
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      stored,
    ) => {
      let version = stored.stream_version().to_int64()
      if version == 2L {
        raise HandlerFailed("secret-payload-do-not-leak")
      }
      delivered.push(version)
    },
  )
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(
      topic,
      on_failure=@eventing_mediator.PublishFailurePolicy::PropagateError,
    ),
    observer=@eventing_bridge.EventingObserver::new(ev => telemetry.push(ev)),
  )
  let err = try {
    ignore(
      sender.send(
        (),
        @eventing_mediator.StreamCommand::new(
          stream_id~,
          command=OrderCommand::Place(item="coat", extras=["scarf", "hat"]),
        ),
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  // Events committed even though publishing failed on index 1 (version 2).
  assert_eq(store.read_stream_sync(stream_id).length(), 3)
  assert_eq(delivered, [1L])
  guard err
    is Some(
      @eventing_mediator.MediatorBridgeError::PostCommitPublishFailed(
        stream_id=failed_stream,
        failure~,
        last_version~,
        cause~,
      ) as bridge_err,
    ) else {
    fail("expected PostCommitPublishFailed")
  }
  assert_eq(failed_stream, stream_id)
  assert_eq(failure.committed_count(), 3)
  assert_eq(failure.failed_event_index(), 1)
  assert_eq(last_version.to_int64(), 3L)
  guard cause is @lander_mediator.MediatorError::PublishFailed(handlers=1, ..) else {
    fail("expected PublishFailed cause")
  }
  assert_false(bridge_err.message().contains("secret-payload-do-not-leak"))
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type=Some(@eventing.StreamType("order")),
      outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
      emitted_count=@eventing_bridge.EventCount::parse(3),
    ),
    @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
      stream_id~,
      failure=@eventing_bridge.PublishFailurePosition::parse(
        committed_count=3,
        failed_event_index=1,
      ),
    ),
  ])
}

///|
async test "PropagateError on batch failure reports failed_event_index 0" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-batch-err")
  let topic : @mediator_async.Topic[
    Unit,
    ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ] = @mediator_async.topic((_, _) => raise HandlerFailed("batch boom"))
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::batch(
      topic,
      on_failure=@eventing_mediator.PublishFailurePolicy::PropagateError,
    ),
  )
  let err = try {
    ignore(
      sender.send(
        (),
        @eventing_mediator.StreamCommand::new(
          stream_id~,
          command=OrderCommand::Place(item="boot", extras=["laces"]),
        ),
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  assert_eq(store.read_stream_sync(stream_id).length(), 2)
  guard err
    is Some(
      @eventing_mediator.MediatorBridgeError::PostCommitPublishFailed(
        stream_id=failed_stream,
        failure~,
        last_version~,
        ..
      ),
    ) else {
    fail("expected PostCommitPublishFailed")
  }
  assert_eq(failed_stream, stream_id)
  assert_eq(failure.committed_count(), 2)
  assert_eq(failure.failed_event_index(), 0)
  assert_eq(last_version.to_int64(), 2L)
}

///|
async test "RecordAndContinue records failure on observer and logger and returns Accepted" {
  let (store, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-continue")
  let memory = @logging.MemoryLogger::new()
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::from_logger(memory).combine(
    @eventing_bridge.EventingObserver::new(ev => telemetry.push(ev)),
  )
  let delivered : Array[Int64] = []
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic((
      _,
      stored,
    ) => {
      let version = stored.stream_version().to_int64()
      if version == 1L {
        raise HandlerFailed("transient subscriber error")
      }
      delivered.push(version)
    },
  )
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(
      topic,
      on_failure=@eventing_mediator.PublishFailurePolicy::RecordAndContinue,
    ),
    observer~,
  )
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="watch", extras=["strap"]),
    ),
  )
  guard outcome is Accepted(state~, events~) else {
    fail("expected Accepted under RecordAndContinue")
  }
  assert_eq(state, Open(items=["watch", "strap"]))
  assert_eq(events.length(), 2)
  assert_eq(store.read_stream_sync(stream_id).length(), 2)
  // Event 1 failed, event 2 still published.
  assert_eq(delivered, [2L])
  assert_eq(telemetry, [
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type=Some(@eventing.StreamType("order")),
      outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
      emitted_count=@eventing_bridge.EventCount::parse(2),
    ),
    @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
      stream_id~,
      failure=@eventing_bridge.PublishFailurePosition::parse(
        committed_count=2,
        failed_event_index=0,
      ),
    ),
  ])
  // MemoryLogger recorded Information for CommandExecuted and Error for PostCommitPublishFailed.
  let log_events = memory.events()
  assert_eq(log_events.length(), 2)
  assert_eq(log_events[0].level, @logging.Level::Information)
  assert_eq(log_events[1].level, @logging.Level::Error)
}

///|
async test "RecordAndContinue on batch failure logs and returns Accepted" {
  let (_, runner) = make_order_env()
  let stream_id = @eventing.StreamId("order-batch-continue")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let topic : @mediator_async.Topic[
    Unit,
    ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ] = @mediator_async.topic((_, _) => raise HandlerFailed("batch error"))
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::batch(
      topic,
      on_failure=@eventing_mediator.PublishFailurePolicy::RecordAndContinue,
    ),
    observer=@eventing_bridge.EventingObserver::new(ev => telemetry.push(ev)),
  )
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="hat", extras=[]),
    ),
  )
  assert_true(outcome.is_accepted())
  assert_eq(telemetry.length(), 2)
  assert_eq(
    telemetry[1],
    @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
      stream_id~,
      failure=@eventing_bridge.PublishFailurePosition::parse(
        committed_count=1,
        failed_event_index=0,
      ),
    ),
  )
}

///|
async test "reject_on_domain_rejection middleware maps Rejected and preserves Accepted and NoOp" {
  let (_, runner) = make_order_env()
  let sender = @eventing_mediator.decider_sender(runner).use_(
    @eventing_mediator.reject_on_domain_rejection(format_order_rejection),
  )
  let stream_id = @eventing.StreamId("order-reject-mw")
  // Accepted passes through.
  let accepted = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::Place(item="bag", extras=[]),
    ),
  )
  assert_true(accepted.is_accepted())
  // NoOp passes through.
  let noop = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id~,
      command=OrderCommand::CheckStatus,
    ),
  )
  assert_true(noop.is_no_op())
  // Rejected becomes MediatorError::Rejected.
  let err = try {
    ignore(
      sender.send(
        (),
        @eventing_mediator.StreamCommand::new(
          stream_id~,
          command=OrderCommand::Place(item="second", extras=[]),
        ),
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(@lander_mediator.MediatorError::Rejected(reason~)) else {
    fail("expected MediatorError::Rejected")
  }
  assert_eq(reason, "order already placed")
}

///|
async test "reactor_topic_handler propagates correlation and causation lineage in emitted order" {
  let reactor : @eventing.Reactor[OrderEvent, FulfillmentCommand] = @eventing.Reactor(react=event => {
      match event {
        Placed(item~) =>
          [
            ReserveInventory(order_id="42", item~),
            SchedulePacking(order_id="42"),
          ]
        ExtraAdded(..) | Confirmed => []
      }
    },
  )
  let received : Array[@eventing_mediator.StreamCommand[FulfillmentCommand]] = []
  let target_sender : @mediator_async.Sender[
    String,
    @eventing_mediator.StreamCommand[FulfillmentCommand],
    Unit,
  ] = @mediator_async.sender((_, cmd) => received.push(cmd))
  let inv_stream = @eventing.StreamId("inventory-42")
  let pack_stream = @eventing.StreamId("packing-42")
  let route_calls = Ref(0)
  let handler = @eventing_mediator.reactor_topic_handler(
    reactor,
    route=cmd => {
      route_calls.val += 1
      match cmd {
        ReserveInventory(..) => inv_stream
        SchedulePacking(..) => pack_stream
      }
    },
    sender=target_sender,
  )
  let topic : @mediator_async.Topic[String, @eventing.StoredEvent[OrderEvent]] = @mediator_async.topic(
    handler,
  )
  // Event with correlation_id and custom secret metadata.
  let corr = @eventing.CorrelationId("corr-order-42")
  let trigger_id = @eventing.EventId("ev-order-placed-1")
  let placed_event = @eventing.StoredEvent(
    event_id=trigger_id,
    stream_id=@eventing.StreamId("order-42"),
    stream_version=@eventing.StreamVersion::first(),
    global_position=@eventing.GlobalPosition::first(),
    event_type=@eventing.EventType("order.placed"),
    recorded_at=@eventing.Timestamp::zero(),
    metadata=@eventing.EventMetadata(correlation_id=corr, custom={
      "auth_token": "secret-should-not-cross-reactor",
    }),
    data=OrderEvent::Placed(item="keyboard"),
  )
  topic.publish("ctx-a", placed_event)
  assert_eq(received.length(), 2)
  assert_eq(received[0].stream_id(), inv_stream)
  assert_eq(
    received[0].command(),
    ReserveInventory(order_id="42", item="keyboard"),
  )
  assert_eq(received[0].metadata().correlation_id(), Some(corr))
  assert_eq(
    received[0].metadata().causation_id(),
    Some(@eventing.CausationId("ev-order-placed-1")),
  )
  assert_eq(received[0].metadata().get("auth_token"), None)
  assert_eq(received[1].stream_id(), pack_stream)
  assert_eq(received[1].command(), SchedulePacking(order_id="42"))
  assert_eq(received[1].metadata().correlation_id(), Some(corr))
  assert_eq(
    received[1].metadata().causation_id(),
    Some(@eventing.CausationId("ev-order-placed-1")),
  )
  // Event without correlation_id still sets causation_id from event_id.
  let no_corr_event = @eventing.StoredEvent(
    event_id=@eventing.EventId("ev-order-placed-2"),
    stream_id=@eventing.StreamId("order-42"),
    stream_version=@eventing.StreamVersion::first().next(),
    global_position=@eventing.GlobalPosition::first().next(),
    event_type=@eventing.EventType("order.placed"),
    recorded_at=@eventing.Timestamp::zero(),
    data=OrderEvent::Placed(item="mouse"),
  )
  topic.publish("ctx-b", no_corr_event)
  assert_eq(received.length(), 4)
  assert_eq(received[2].metadata().correlation_id(), None)
  assert_eq(
    received[2].metadata().causation_id(),
    Some(@eventing.CausationId("ev-order-placed-2")),
  )
  // Event that produces zero commands does not invoke route or sender.
  let before_zero_route = route_calls.val
  let confirmed_event = @eventing.StoredEvent(
    event_id=@eventing.EventId("ev-order-confirmed-3"),
    stream_id=@eventing.StreamId("order-42"),
    stream_version=@eventing.StreamVersion::first().next().next(),
    global_position=@eventing.GlobalPosition::first().next().next(),
    event_type=@eventing.EventType("order.confirmed"),
    recorded_at=@eventing.Timestamp::zero(),
    data=OrderEvent::Confirmed,
  )
  topic.publish("ctx-c", confirmed_event)
  assert_eq(received.length(), 4)
  assert_eq(route_calls.val, before_zero_route)
}

///|
async test "end-to-end decider_sender to reactor_topic_handler persists causal lineage" {
  let clock = @eventing_testing.FakeClock(initial=@eventing.Timestamp::zero())
  let store = @eventing_memory.InMemoryEventStore(clock=clock.clock())
  let order_ids = @eventing_testing.SequentialIdGenerator(prefix="ord-ev")
  let fulfillment_ids = @eventing_testing.SequentialIdGenerator(prefix="ful-ev")
  let fulfillment_runner = @eventing.DeciderRunner(
    store~,
    decider=fulfillment_decider(),
    codec=fulfillment_codec(),
    id_generator=fulfillment_ids.id_generator(),
    stream_type=@eventing.StreamType("fulfillment"),
  )
  let fulfillment_sender = @eventing_mediator.decider_sender(fulfillment_runner)
  let fulfillment_stream = @eventing.StreamId("fulfillment-99")
  let reactor : @eventing.Reactor[OrderEvent, FulfillmentCommand] = @eventing.Reactor(react=event => {
      match event {
        Placed(item~) => [ReserveInventory(order_id="99", item~)]
        ExtraAdded(..) | Confirmed => []
      }
    },
  )
  let order_topic : @mediator_async.Topic[
    Unit,
    @eventing.StoredEvent[OrderEvent],
  ] = @mediator_async.topic(
    @eventing_mediator.reactor_topic_handler(
      reactor,
      route=_ => fulfillment_stream,
      sender=fulfillment_sender,
    ),
  )
  let order_runner = @eventing.DeciderRunner(
    store~,
    decider=order_decider(),
    codec=order_codec(),
    id_generator=order_ids.id_generator(),
    stream_type=@eventing.StreamType("order"),
  )
  let order_sender = @eventing_mediator.decider_sender(
    order_runner,
    publish=@eventing_mediator.EventPublisher::per_event(order_topic),
  )
  let corr = @eventing.CorrelationId("corr-e2e-99")
  let outcome = order_sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id=@eventing.StreamId("order-99"),
      command=OrderCommand::Place(item="monitor", extras=[]),
      metadata=@eventing.EventMetadata(correlation_id=corr),
    ),
  )
  guard outcome is Accepted(events=order_events, ..) else {
    fail("expected Accepted order")
  }
  let trigger_event_id = order_events[0].event_id()
  let fulfillment_events = store.read_stream_sync(fulfillment_stream)
  assert_eq(fulfillment_events.length(), 1)
  assert_eq(fulfillment_events[0].metadata().correlation_id(), Some(corr))
  assert_eq(
    fulfillment_events[0].metadata().causation_id(),
    Some(@eventing.CausationId(trigger_event_id.as_string())),
  )
}
