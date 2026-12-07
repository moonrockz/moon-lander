///|
#derive(Eq, Debug)
enum OrderCommand {
  Place(Int32)
  AddItems(Int32)
  Confirm
  NoOp
  FailDomain(String)
}

///|
#derive(Eq, Debug)
enum OrderEvent {
  Placed(Int32)
  ItemsAdded(Int32)
  Confirmed
}

///|
#derive(Eq, Debug)
enum OrderState {
  Empty
  Pending(Int32)
  Confirmed(Int32)
}

///|
#derive(Eq, Debug)
enum OrderRejection {
  AlreadyPlaced
  NotPlaced
  AlreadyTerminal
  Custom(String)
}

///|
fn order_decider() -> @eventing.Decider[
  OrderCommand,
  OrderState,
  OrderEvent,
  OrderRejection,
] {
  @eventing.Decider(
    initial=Empty,
    decide=(command, state) => {
      match (command, state) {
        (NoOp, _) => Ok([])
        (FailDomain(reason), _) => Err(Custom(reason))
        (Place(qty), Empty) => Ok([Placed(qty)])
        (Place(_), _) => Err(AlreadyPlaced)
        (AddItems(qty), Pending(_)) => Ok([ItemsAdded(qty)])
        (AddItems(_), Empty) => Err(NotPlaced)
        (AddItems(_), Confirmed(_)) => Err(AlreadyTerminal)
        (Confirm, Pending(_)) => Ok([Confirmed])
        (Confirm, Empty) => Err(NotPlaced)
        (Confirm, Confirmed(_)) => Err(AlreadyTerminal)
      }
    },
    evolve=(state, event) => {
      match (state, event) {
        (_, Placed(qty)) => Pending(qty)
        (Pending(qty), ItemsAdded(delta)) => Pending(qty + delta)
        (Pending(qty), Confirmed) => Confirmed(qty)
        (other, _) => other
      }
    },
    is_terminal=state => state is Confirmed(_),
  )
}

///|
fn order_codec() -> @eventing.EventCodec[OrderEvent] {
  let placed_type = @eventing.EventType("order.placed") catch { _ => panic() }
  let added_type = @eventing.EventType("order.items_added") catch {
    _ => panic()
  }
  let confirmed_type = @eventing.EventType("order.confirmed") catch {
    _ => panic()
  }
  @eventing.EventCodec(
    encode=event => {
      match event {
        Placed(qty) =>
          @eventing.EncodedEvent(
            event_type=placed_type,
            payload=@eventing.Payload::Json(@json.Json::number(qty.to_double())),
          )
        ItemsAdded(delta) =>
          @eventing.EncodedEvent(
            event_type=added_type,
            payload=@eventing.Payload::Json(
              @json.Json::number(delta.to_double()),
            ),
          )
        Confirmed =>
          @eventing.EncodedEvent(
            event_type=confirmed_type,
            payload=@eventing.Payload::Json(@json.Json::null()),
          )
      }
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("order.placed", @eventing.Payload::Json(Number(n, ..))) =>
          Placed(n.to_int())
        ("order.items_added", @eventing.Payload::Json(Number(n, ..))) =>
          ItemsAdded(n.to_int())
        ("order.confirmed", _) => Confirmed
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
fn order_snapshot_codec(
  schema_version~ : @eventing.SchemaVersion = @eventing.SchemaVersion::first(),
) -> @eventing.SnapshotCodec[OrderState] {
  let snap_type = @eventing.EventType("order.snapshot") catch { _ => panic() }
  @eventing.SnapshotCodec(
    schema_version~,
    encode=state => {
      match state {
        Empty => @eventing.Payload::Json(@json.Json::string("empty"))
        Pending(qty) =>
          @eventing.Payload::Json(@json.Json::string("pending:\{qty}"))
        Confirmed(qty) =>
          @eventing.Payload::Json(@json.Json::string("confirmed:\{qty}"))
      }
    },
    decode=payload => {
      match payload {
        @eventing.Payload::Json(String("empty")) => Empty
        @eventing.Payload::Json(String(text)) if text.has_prefix("pending:") => {
          let raw = text[8:].to_owned()
          let qty = @string.parse_int(raw) catch {
            _ =>
              raise @eventing.CodecError::MalformedPayload(
                event_type=snap_type,
                reason="invalid pending snapshot qty",
              )
          }
          Pending(qty)
        }
        @eventing.Payload::Json(String(text)) if text.has_prefix("confirmed:") => {
          let raw = text[10:].to_owned()
          let qty = @string.parse_int(raw) catch {
            _ =>
              raise @eventing.CodecError::MalformedPayload(
                event_type=snap_type,
                reason="invalid confirmed snapshot qty",
              )
          }
          Confirmed(qty)
        }
        _ =>
          raise @eventing.CodecError::MalformedPayload(
            event_type=snap_type,
            reason="invalid snapshot payload",
          )
      }
    },
  )
}

///|
fn sequential_id_generator(prefix : String) -> @eventing.IdGenerator {
  let next_num = Ref(0)
  @eventing.IdGenerator(() => {
    next_num.val += 1
    @eventing.EventId("\{prefix}-\{next_num.val}") catch {
      _ => panic()
    }
  })
}

///|
struct CountingEventStore {
  inner : @eventing_mem.InMemoryEventStore
  read_stream_calls : Ref[Int32]
  read_from_versions : Array[@eventing.StreamVersion?]
  append_calls : Ref[Int32]
  expected_versions : Array[@eventing.ExpectedVersion]
  before_append : Ref[(Int32) -> Unit]
  fail_append : Ref[@eventing.EventStoreError?]
}

///|
fn CountingEventStore::new(
  clock~ : @eventing.Clock = @eventing.Clock::fixed(@eventing.Timestamp::zero()),
) -> CountingEventStore {
  {
    inner: @eventing_mem.InMemoryEventStore(clock~),
    read_stream_calls: Ref(0),
    read_from_versions: [],
    append_calls: Ref(0),
    expected_versions: [],
    before_append: Ref(_ => ()),
    fail_append: Ref(None),
  }
}

///|
impl @eventing.EventStore for CountingEventStore with fn append(
  self,
  stream_id,
  expected,
  events,
  stream_type~,
) {
  self.append_calls.val += 1
  let call_index = self.append_calls.val
  (self.before_append.val)(call_index)
  self.expected_versions.push(expected)
  if self.fail_append.val is Some(err) {
    raise err
  }
  self.inner.append_sync(stream_id, expected, events, stream_type?)
}

///|
impl @eventing.EventStore for CountingEventStore with fn read_stream(
  self,
  stream_id,
  options~,
) {
  self.read_stream_calls.val += 1
  self.read_from_versions.push(options.from_version())
  self.inner.read_stream_sync(stream_id, options~)
}

///|
impl @eventing.EventStore for CountingEventStore with fn read_all(
  self,
  options~,
) {
  self.inner.read_all_sync(options~)
}

///|
impl @eventing.EventStore for CountingEventStore with fn stream_version(
  self,
  stream_id,
) {
  self.inner.stream_version_sync(stream_id)
}

///|
/// Capture a real `@actors_rt.Reply[T]` and its pending answer task without
/// spawning an actor or using any clock.
async fn[T] capture_reply(
  group : @aio.TaskGroup,
) -> (@actors_rt.Reply[T], @aio.Task[T]) {
  let captured : @aqueue.Queue[@actors_rt.Reply[T]] = @aqueue.Queue(
    kind=Unbounded,
  )
  let subject : @actors_rt.Subject[@actors_rt.Reply[T]] = @actors_rt.Subject::new(
    send=reply => {
      captured.put(reply)
      @actors_rt.SendOutcome::Admitted
    },
    try_send=_ => @actors_policy.Admission::Closed,
  )
  let waiter = group.spawn(() => {
    subject.ask(reply => reply, timeout=@actors_rt.WaitPolicy::UntilStopped)
  })
  let reply = captured.get()
  (reply, waiter)
}

///|
async test "ACT-1: sequential commands execute warm without re-reading stream and QueryState returns evolved state" {
  let store = CountingEventStore::new()
  let stream_id = @eventing.StreamId("order-1")
  let stream_type = @eventing.StreamType("order")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("ev"),
      stream_type~,
      observer~,
    )
    assert_eq(store.read_stream_calls.val, 1)
    assert_eq(actor.state(), Empty)
    assert_eq(store.read_stream_calls.val, 1)

    let first = actor.execute(Place(3))
    guard first is Accepted(state=Pending(3), events=first_events) else {
      fail("expected Accepted on Place")
    }
    assert_eq(first_events.length(), 1)
    assert_eq(first_events[0].data(), Placed(3))

    let second = actor.execute(AddItems(2))
    guard second is Accepted(state=Pending(5), events=second_events) else {
      fail("expected Accepted on AddItems")
    }
    assert_eq(second_events.length(), 1)
    assert_eq(second_events[0].data(), ItemsAdded(2))

    // Warm execution never re-reads the stream between commands or on QueryState.
    assert_eq(actor.state(), Pending(5))
    assert_eq(store.read_stream_calls.val, 1)
    assert_eq(store.append_calls.val, 2)
    assert_eq(store.expected_versions, [
      @eventing.ExpectedVersion::NoStream,
      @eventing.ExpectedVersion::Exact(@eventing.StreamVersion::first()),
    ])

    let noop = actor.execute(NoOp)
    assert_eq(noop, @eventing.CommandOutcome::NoOp(state=Pending(5)))
    let rejected = actor.execute(Place(9))
    assert_eq(
      rejected,
      @eventing.CommandOutcome::Rejected(rejection=AlreadyPlaced),
    )
    assert_eq(store.append_calls.val, 2)

    actor.stop()
    assert_eq(actor.join(), Pending(5))
  })
  assert_eq(telemetry.length(), 4)
}

///|
async test "ACT-1: startup hydration restores stream with upcaster, pagination, and snapshot policy" {
  let store = CountingEventStore::new()
  let snap_store = @eventing_mem.InMemorySnapshotStore()
  let stream_id = @eventing.StreamId("order-hydrated")
  let legacy_type = @eventing.EventType("order.placed.v1")
  let modern_type = @eventing.EventType("order.placed")

  // Seed a legacy v1 event directly into the event store.
  ignore(
    store.inner.append_sync(stream_id, @eventing.ExpectedVersion::NoStream, [
      @eventing.ProposedEvent(
        event_id=@eventing.EventId("seed-1"),
        event_type=legacy_type,
        payload=@eventing.Payload::Json(@json.Json::number(4.0)),
      ),
    ]),
  )
  let upcaster = @eventing.Upcaster::for_event_type(legacy_type, payload => {
    (modern_type, payload)
  })
  let snap_codec = order_snapshot_codec()
  let clock = @eventing.Clock::fixed(@eventing.Timestamp::zero())
  let snap_cfg = @eventing_actors.SnapshotConfig::new(
    store=snap_store,
    codec=snap_codec,
    clock~,
    policy=@eventing.SnapshotPolicy::every(2),
  )

  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("up"),
      upcaster~,
      read_batch_size=@eventing.BatchSize(1),
      snapshots=snap_cfg,
    )
    assert_eq(actor.state(), Pending(4))
    // Appending at version 2 triggers SnapshotPolicy::every(2).
    let added = actor.execute(AddItems(6))
    guard added is Accepted(state=Pending(10), ..) else {
      fail("expected Accepted")
    }
    assert_eq(store.expected_versions, [
      @eventing.ExpectedVersion::Exact(@eventing.StreamVersion::first()),
    ])
    actor.stop()
    assert_eq(actor.join(), Pending(10))
  })

  // Verify snapshot was persisted at version 2.
  guard snap_store.load_sync(stream_id) is Some(saved_snap) else {
    fail("expected snapshot at version 2")
  }
  let v2 = @eventing.StreamVersion(2L)
  assert_eq(saved_snap.stream_version(), v2)

  // Append a tail event at version 3 and verify a newly spawned actor restores
  // from the snapshot and reads only from version 3 onward.
  let encoded_tail = order_codec().encode(ItemsAdded(5))
  ignore(
    store.inner.append_sync(stream_id, @eventing.ExpectedVersion::Exact(v2), [
      encoded_tail.to_proposed_event(event_id=@eventing.EventId("seed-3")),
    ]),
  )
  store.read_from_versions.clear()

  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("snap"),
      upcaster~,
      snapshots=@eventing_actors.SnapshotConfig::read_only(
        store=snap_store,
        codec=snap_codec,
      ),
    )
    assert_eq(actor.state(), Pending(15))
    assert_eq(store.read_from_versions, [Some(@eventing.StreamVersion(3L))])
    actor.stop()
    assert_eq(actor.join(), Pending(15))
  })

  // Incompatible snapshot schema version falls back to full stream fold.
  store.read_from_versions.clear()
  let v2_schema = @eventing.SchemaVersion(2)
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("fallback"),
      upcaster~,
      snapshots=@eventing_actors.SnapshotConfig::read_only(
        store=snap_store,
        codec=order_snapshot_codec(schema_version=v2_schema),
      ),
    )
    assert_eq(actor.state(), Pending(15))
    assert_eq(store.read_from_versions, [None])
    actor.stop()
    assert_eq(actor.join(), Pending(15))
  })
}

///|
async test "ACT-1: external writer concurrency conflict re-hydrates and retries cleanly" {
  let store = CountingEventStore::new()
  let stream_id = @eventing.StreamId("order-conflict")
  let codec = order_codec()
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec~,
      id_generator=sequential_id_generator("c"),
      retry_policy=@eventing.RetryPolicy(max_attempts=3),
    )
    ignore(actor.execute(Place(1)))
    assert_eq(actor.state(), Pending(1))

    // External writer sneaks an event in right before the actor's next append.
    let external_done = Ref(false)
    store.before_append.val = _ => {
      if !external_done.val {
        external_done.val = true
        let ext = codec.encode(ItemsAdded(10)) catch { _ => panic() }
        ignore(
          store.inner.append_sync(
            stream_id,
            @eventing.ExpectedVersion::Exact(@eventing.StreamVersion::first()),
            [
              ext.to_proposed_event(
                event_id=@eventing.EventId("ext-1") catch { _ => panic() },
              ),
            ],
          ) catch {
            _ => panic()
          },
        )
      }
    }

    let outcome = actor.execute(AddItems(2))
    guard outcome is Accepted(state=Pending(13), events~) else {
      fail("expected Accepted after conflict re-hydration")
    }
    assert_eq(events.length(), 1)
    assert_eq(events[0].stream_version(), @eventing.StreamVersion(3L))
    assert_eq(actor.state(), Pending(13))
    // 1 startup read + 1 re-hydration read after conflict.
    assert_eq(store.read_stream_calls.val, 2)
    actor.stop()
    assert_eq(actor.join(), Pending(13))
  })
}

///|
async test "ACT-1: retry ceiling exhaustion replies with ConcurrencyConflict and syncs cached state" {
  let store = CountingEventStore::new()
  let stream_id = @eventing.StreamId("order-exhaust")
  let codec = order_codec()
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec~,
      id_generator=sequential_id_generator("ex"),
      retry_policy=@eventing.RetryPolicy(max_attempts=2),
      observer~,
    )
    ignore(actor.execute(Place(1)))

    // External writer advances the stream before every append attempt.
    let ext_seq = Ref(0)
    store.before_append.val = _ => {
      ext_seq.val += 1
      let current_ver = store.inner.stream_version_sync(stream_id)
      let expected = match current_ver {
        None => @eventing.ExpectedVersion::NoStream
        Some(v) => @eventing.ExpectedVersion::Exact(v)
      }
      let ext = codec.encode(ItemsAdded(10)) catch { _ => panic() }
      ignore(
        store.inner.append_sync(stream_id, expected, [
          ext.to_proposed_event(
            event_id=@eventing.EventId("ext-ex-\{ext_seq.val}") catch {
              _ => panic()
            },
          ),
        ]) catch {
          _ => panic()
        },
      )
    }

    let result = try {
      ignore(actor.execute(AddItems(1)))
      "succeeded"
    } catch {
      @eventing.EventStoreError::ConcurrencyConflict(..) => "conflict"
      _ => "other"
    }
    assert_eq(result, "conflict")
    // Two conflicting external writes (+10, +10) were synced into warm state!
    assert_eq(actor.state(), Pending(21))
    assert_eq(
      telemetry.last(),
      Some(
        @eventing_bridge.EventingTelemetryEvent::CommandFailed(
          stream_id~,
          stream_type=None,
          error_kind=@eventing_bridge.EventStoreErrorKind::ConcurrencyConflict,
        ),
      ),
    )
    actor.stop()
    assert_eq(actor.join(), Pending(21))
  })
}

///|
async test "ACT-1: non-conflict store error propagates without retry" {
  let store = CountingEventStore::new()
  let stream_id = @eventing.StreamId("order-err")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  store.fail_append.val = Some(
    @eventing.EventStoreError::StorageError(reason="disk full"),
  )
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("err"),
      retry_policy=@eventing.RetryPolicy(max_attempts=3),
      observer~,
    )
    let result = try {
      ignore(actor.execute(Place(1)))
      "ok"
    } catch {
      @eventing.EventStoreError::StorageError(reason="disk full") => "storage"
      _ => "other"
    }
    assert_eq(result, "storage")
    assert_eq(store.append_calls.val, 1)
    assert_eq(actor.state(), Empty)
    assert_eq(telemetry, [
      @eventing_bridge.EventingTelemetryEvent::CommandFailed(
        stream_id~,
        stream_type=None,
        error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
      ),
    ])
    actor.stop()
    assert_eq(actor.join(), Empty)
  })
}

///|
async test "ACT-1: StopAfterReply delivers reply first then terminates cleanly while KeepAlive stays alive" {
  let store = CountingEventStore::new()
  let stream_stop = @eventing.StreamId("order-stop")
  let stream_keep = @eventing.StreamId("order-keep")
  @actors_rt.scope(scope => {
    let stop_actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id=stream_stop,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("st"),
      terminal_behavior=@eventing_actors.TerminalBehavior::StopAfterReply,
    )
    ignore(stop_actor.execute(Place(7)))
    let outcome = stop_actor.execute(Confirm)
    guard outcome is Accepted(state=Confirmed(7), ..) else {
      fail("expected Confirmed(7) reply before stop")
    }
    // Actor terminates cleanly and join returns the terminal state.
    assert_eq(stop_actor.join(), Confirmed(7))
    let after = try {
      ignore(stop_actor.state())
      "alive"
    } catch {
      @actors_rt.ActorError::Closed(_) => "closed"
      _ => "other"
    }
    assert_eq(after, "closed")

    let keep_actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id=stream_keep,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("kp"),
      terminal_behavior=@eventing_actors.TerminalBehavior::KeepAlive,
    )
    ignore(keep_actor.execute(Place(4)))
    ignore(keep_actor.execute(Confirm))
    assert_eq(keep_actor.state(), Confirmed(4))
    keep_actor.stop()
    assert_eq(keep_actor.join(), Confirmed(4))
  })
}

///|
async test "ACT-1: post-commit fan-out to Topic and Subject skips no-ops and rejections and handles closed target" {
  let store = CountingEventStore::new()
  let stream_topic = @eventing.StreamId("order-topic")
  let stream_subject = @eventing.StreamId("order-subject")
  let telemetry : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    telemetry.push(event)
  })
  @actors_rt.scope(scope => {
    // 1. Topic fan-out
    let topic : @actors_rt.Topic[@eventing.StoredEvent[OrderEvent]] = @actors_rt.Topic::new()
    let seen_topic : Array[OrderEvent] = []
    let topic_queue : @aqueue.Queue[@eventing.StoredEvent[OrderEvent]] = @aqueue.Queue(
      kind=Unbounded,
    )
    ignore(scope.subscribe(topic, @actors_rt.Subject::from_queue(topic_queue)))

    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id=stream_topic,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("ft"),
      fan_out=@eventing_actors.EventFanOut::Topic(topic),
      observer~,
    )
    ignore(actor.execute(NoOp))
    ignore(actor.execute(FailDomain("nope")))
    ignore(actor.execute(Place(2)))
    ignore(actor.execute(AddItems(3)))
    seen_topic.push(topic_queue.get().data())
    seen_topic.push(topic_queue.get().data())
    assert_eq(seen_topic, [Placed(2), ItemsAdded(3)])
    assert_true(topic_queue.try_get() is None)

    // Closed topic records PostCommitPublishFailed while still returning Accepted.
    topic.close()
    let after_close = actor.execute(Confirm)
    guard after_close is Accepted(state=Confirmed(5), ..) else {
      fail("expected Accepted even when topic is closed")
    }
    assert_eq(actor.state(), Confirmed(5))
    let saw_publish_failure = telemetry
      .iter()
      .any(event => {
        match event {
          @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
            stream_id~,
            failure~,
          ) =>
            stream_id == stream_topic &&
            failure.committed_count() == 1 &&
            failure.failed_event_index() == 0
          _ => false
        }
      })
    assert_true(saw_publish_failure)
    actor.stop()
    assert_eq(actor.join(), Confirmed(5))

    // 2. Subject fan-out
    let subject_queue : @aqueue.Queue[@eventing.StoredEvent[OrderEvent]] = @aqueue.Queue(
      kind=Unbounded,
    )
    let actor2 = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id=stream_subject,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("fs"),
      fan_out=@eventing_actors.EventFanOut::Subject(
        @actors_rt.Subject::from_queue(subject_queue),
      ),
    )
    ignore(actor2.execute(NoOp))
    ignore(actor2.execute(Place(8)))
    let received = subject_queue.get()
    assert_eq(received.data(), Placed(8))
    assert_eq(received.stream_id(), stream_subject)
    assert_true(subject_queue.try_get() is None)
    actor2.stop()
    assert_eq(actor2.join(), Pending(8))
  })
}

///|
struct FailingSnapshotStore {}

///|
impl @eventing.SnapshotStore for FailingSnapshotStore with fn load(_, _) {
  None
}

///|
impl @eventing.SnapshotStore for FailingSnapshotStore with fn save(_, _) {
  raise @eventing.EventStoreError::StorageError(reason="snapshot disk full")
}

///|
async test "ACT-1: snapshot save failure after terminal commit still fans out committed event and stops" {
  let store = CountingEventStore::new()
  let stream_id = @eventing.StreamId("order-snap-fail")
  let topic : @actors_rt.Topic[@eventing.StoredEvent[OrderEvent]] = @actors_rt.Topic::new()
  let queue : @aqueue.Queue[@eventing.StoredEvent[OrderEvent]] = @aqueue.Queue(
    kind=Unbounded,
  )
  @actors_rt.scope(scope => {
    ignore(scope.subscribe(topic, @actors_rt.Subject::from_queue(queue)))
    let snap_cfg = @eventing_actors.SnapshotConfig::new(
      store=FailingSnapshotStore::{ },
      codec=order_snapshot_codec(),
      clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
      policy=@eventing.SnapshotPolicy::every(2),
    )
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("sf"),
      snapshots=snap_cfg,
      terminal_behavior=@eventing_actors.TerminalBehavior::StopAfterReply,
      fan_out=@eventing_actors.EventFanOut::Topic(topic),
    )
    ignore(actor.execute(Place(3)))
    assert_eq(queue.get().data(), Placed(3))

    // Version 2 commits Confirmed (terminal) and triggers SnapshotPolicy::every(2),
    // which fails; the committed event still fans out and the actor stops cleanly.
    let outcome = try {
      ignore(actor.execute(Confirm))
      "ok"
    } catch {
      @eventing.EventStoreError::StorageError(reason="snapshot disk full") =>
        "snap-err"
      _ => "other"
    }
    assert_eq(outcome, "snap-err")
    assert_eq(queue.get().data(), Confirmed)
    assert_eq(actor.join(), Confirmed(3))
  })
}

///|
async test "ACT-1/TST-1: pure decider_receive runs deterministically with run_messages and run_test" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let stream_id = @eventing.StreamId("order-pure")
  let receive = @eventing_actors.decider_receive(
    stream_id~,
    store~,
    decider=order_decider(),
    codec=order_codec(),
    id_generator=sequential_id_generator("pure"),
    terminal_behavior=@eventing_actors.TerminalBehavior::StopAfterReply,
  )

  // Drive with run_messages without spawning any actor scope.
  @aio.with_task_group(group => {
    let (r1, w1) = capture_reply(group)
    let (r2, w2) = capture_reply(group)
    let (r3, w3) = capture_reply(group)
    let (r4, w4) = capture_reply(group)
    let messages : Array[
      @eventing_actors.DeciderMessage[
        OrderCommand,
        OrderState,
        OrderEvent,
        OrderRejection,
      ],
    ] = [
      Execute(
        command=Place(10),
        metadata=@eventing.EventMetadata::empty(),
        reply=r1,
      ),
      QueryState(reply=r2),
      Execute(
        command=FailDomain("bad"),
        metadata=@eventing.EventMetadata::empty(),
        reply=r3,
      ),
      Execute(
        command=AddItems(5),
        metadata=@eventing.EventMetadata::empty(),
        reply=r4,
      ),
      Stop,
    ]
    let final_state = @actors_rt.run_messages(receive, messages)
    assert_eq(final_state, Some(Pending(15)))
    guard w1.wait() is Ok(Accepted(state=Pending(10), ..)) else {
      fail("expected Accepted(Pending(10))")
    }
    assert_eq(w2.wait(), Pending(10))
    assert_eq(
      w3.wait(),
      Ok(@eventing.CommandOutcome::Rejected(rejection=Custom("bad"))),
    )
    guard w4.wait() is Ok(Accepted(state=Pending(15), ..)) else {
      fail("expected Accepted(Pending(15))")
    }
  })

  // Reuse the same immutable Receive value with run_test: it re-hydrates from
  // the store, reaches terminal state under StopAfterReply, and leaves trailing
  // messages unprocessed.
  @aio.with_task_group(group => {
    let (r_state, w_state) = capture_reply(group)
    let (r_confirm, w_confirm) = capture_reply(group)
    let (r_trailing, _w_trailing) = capture_reply(group)
    let run = @actors_rt.run_test(receive, [
      QueryState(reply=r_state),
      Execute(
        command=Confirm,
        metadata=@eventing.EventMetadata::empty(),
        reply=r_confirm,
      ),
      QueryState(reply=r_trailing),
    ])
    assert_eq(run.result(), Some(Confirmed(15)))
    assert_eq(run.remaining().length(), 1)
    assert_eq(w_state.wait(), Pending(15))
    guard w_confirm.wait() is Ok(Accepted(state=Confirmed(15), ..)) else {
      fail("expected Accepted(Confirmed(15))")
    }
    // Cancel the waiter for the unprocessed trailing query so the task group exits cleanly.
    _w_trailing.cancel()
  })
}
