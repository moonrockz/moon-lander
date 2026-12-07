///|
#derive(Eq, @debug.Debug)
enum OrderCommand {
  Place(item~ : String, extras~ : Array[String])
  Confirm
  CheckStatus
}

///|
#derive(Eq, @debug.Debug)
enum OrderEvent {
  Placed(item~ : String)
  ExtraAdded(extra~ : String)
  Confirmed
}

///|
#derive(Eq, @debug.Debug)
enum OrderState {
  Empty
  Open(items~ : Array[String])
  Closed(items~ : Array[String])
}

///|
#derive(Eq, @debug.Debug)
enum OrderRejection {
  AlreadyPlaced
  NotPlaced
  AlreadyClosed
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
    decide=(cmd, state) => {
      match (cmd, state) {
        (Place(item~, extras~), Empty) => {
          let emitted : Array[OrderEvent] = [Placed(item~)]
          for extra in extras {
            emitted.push(ExtraAdded(extra~))
          }
          Ok(ReadOnlyArray::from_array(emitted))
        }
        (Place(..), Open(..)) => Err(AlreadyPlaced)
        (Place(..), Closed(..)) => Err(AlreadyClosed)
        (Confirm, Empty) => Err(NotPlaced)
        (Confirm, Open(..)) => Ok([Confirmed])
        (Confirm, Closed(..)) => Err(AlreadyClosed)
        (CheckStatus, _) => Ok([])
      }
    },
    evolve=(state, event) => {
      match (state, event) {
        (Empty, Placed(item~)) => Open(items=[item])
        (Open(items~), ExtraAdded(extra~)) => {
          let next = items.copy()
          next.push(extra)
          Open(items=next)
        }
        (Open(items~), Confirmed) => Closed(items~)
        _ => state
      }
    },
    is_terminal=state => {
      match state {
        Closed(..) => true
        Empty | Open(..) => false
      }
    },
  )
}

///|
fn order_codec() -> @eventing.EventCodec[OrderEvent] {
  @eventing.EventCodec(
    encode=event => {
      match event {
        Placed(item~) =>
          @eventing.EncodedEvent(
            event_type=@eventing.EventType("order.placed") catch {
              _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
            },
            payload=@eventing.Payload::Json(@json.Json::string(item)),
          )
        ExtraAdded(extra~) =>
          @eventing.EncodedEvent(
            event_type=@eventing.EventType("order.extra_added") catch {
              _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
            },
            payload=@eventing.Payload::Json(@json.Json::string(extra)),
          )
        Confirmed =>
          @eventing.EncodedEvent(
            event_type=@eventing.EventType("order.confirmed") catch {
              _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
            },
            payload=@eventing.Payload::Json(@json.Json::null()),
          )
      }
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("order.placed", Json(String(item))) => Placed(item~)
        ("order.extra_added", Json(String(extra))) => ExtraAdded(extra~)
        ("order.confirmed", Json(_)) => Confirmed
        (_, Binary(_, ..)) =>
          raise @eventing.CodecError::PayloadMismatch(
            event_type~,
            expected=@eventing.PayloadKind::Json,
            actual=@eventing.PayloadKind::Binary,
          )
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
fn format_order_rejection(rejection : OrderRejection) -> String {
  match rejection {
    AlreadyPlaced => "order already placed"
    NotPlaced => "order not placed"
    AlreadyClosed => "order already closed"
  }
}

///|
#derive(Debug)
suberror SyncTopicError {
  SubscriberBoom(String)
}

///|
test "StreamCommand constructs immutably and with_metadata leaves original unchanged" {
  let stream_id = @eventing.StreamId("order-1")
  let initial_cmd = @eventing_mediator.StreamCommand::new(
    stream_id~,
    command=OrderCommand::Confirm,
  )
  assert_eq(initial_cmd.stream_id(), stream_id)
  assert_eq(initial_cmd.command(), OrderCommand::Confirm)
  assert_eq(initial_cmd.metadata(), @eventing.EventMetadata::empty())
  let meta = @eventing.EventMetadata(
    correlation_id=@eventing.CorrelationId("corr-42"),
    causation_id=@eventing.CausationId("cause-9"),
  )
  let enriched = initial_cmd.with_metadata(meta)
  assert_eq(enriched.stream_id(), stream_id)
  assert_eq(enriched.command(), OrderCommand::Confirm)
  assert_eq(enriched.metadata(), meta)
  // Earlier value remains unchanged.
  assert_eq(initial_cmd.metadata(), @eventing.EventMetadata::empty())
  let constructed_with_meta = @eventing_mediator.StreamCommand::new(
    stream_id~,
    command=OrderCommand::Confirm,
    metadata=meta,
  )
  assert_eq(constructed_with_meta, enriched)
}

///|
test "EventPublisher defaults and explicit options expose immutable configuration" {
  let per_event_topic : @mediator_async.Topic[
    Unit,
    @eventing.StoredEvent[OrderEvent],
  ] = @mediator_async.topic((_, _) => ())
  let default_per_event = @eventing_mediator.EventPublisher::per_event(
    per_event_topic,
  )
  assert_eq(
    default_per_event.dispatch_mode(),
    @eventing_mediator.DispatchMode::Sequential,
  )
  assert_eq(
    default_per_event.failure_policy(),
    @eventing_mediator.PublishFailurePolicy::PropagateError,
  )
  let batch_topic : @mediator_async.Topic[
    Unit,
    ReadOnlyArray[@eventing.StoredEvent[OrderEvent]],
  ] = @mediator_async.topic((_, _) => ())
  let custom_batch = @eventing_mediator.EventPublisher::batch(
    batch_topic,
    dispatch=@eventing_mediator.DispatchMode::Concurrent,
    on_failure=@eventing_mediator.PublishFailurePolicy::RecordAndContinue,
  )
  assert_eq(
    custom_batch.dispatch_mode(),
    @eventing_mediator.DispatchMode::Concurrent,
  )
  assert_eq(
    custom_batch.failure_policy(),
    @eventing_mediator.PublishFailurePolicy::RecordAndContinue,
  )
}

///|
test "decider_step_sender runs pure decider through sync mediator middleware" {
  let trace : Array[String] = []
  let sender : @lander_mediator.Sender[
    String,
    (OrderState, OrderCommand),
    Result[
      @eventing_mediator.DeciderDecision[OrderState, OrderEvent],
      OrderRejection,
    ],
  ] = @eventing_mediator.decider_step_sender(order_decider())
    .use_(@lander_mediator.before((ctx, _) => trace.push("before:\{ctx}")))
    .use_(
      @lander_mediator.after((ctx, _, res) => {
        let tag = match res {
          Ok(_) => "ok"
          Err(_) => "err"
        }
        trace.push("after:\{ctx}:\{tag}")
      }),
    )
  // Accepted multi-event step.
  let placed = sender.send(
    "req-1",
    (Empty, Place(item="widget", extras=["rush", "gift"])),
  )
  guard placed is Ok(decision) else { fail("expected Ok decision") }
  assert_eq(decision.state_before(), Empty)
  assert_eq(decision.state_after(), Open(items=["widget", "rush", "gift"]))
  assert_eq(decision.events(), [
    Placed(item="widget"),
    ExtraAdded(extra="rush"),
    ExtraAdded(extra="gift"),
  ])
  assert_false(decision.is_terminal())
  assert_false(decision.is_no_op())
  // No-op step.
  let noop = sender.send("req-2", (decision.state_after(), CheckStatus))
  guard noop is Ok(noop_decision) else { fail("expected Ok no-op decision") }
  assert_eq(noop_decision.state_before(), decision.state_after())
  assert_eq(noop_decision.state_after(), decision.state_after())
  assert_eq(noop_decision.events(), [])
  assert_true(noop_decision.is_no_op())
  assert_false(noop_decision.is_terminal())
  // Terminal step.
  let confirmed = sender.send("req-3", (decision.state_after(), Confirm))
  guard confirmed is Ok(term_decision) else { fail("expected Ok terminal") }
  assert_eq(
    term_decision.state_after(),
    Closed(items=["widget", "rush", "gift"]),
  )
  assert_eq(term_decision.events(), [Confirmed])
  assert_true(term_decision.is_terminal())
  assert_false(term_decision.is_no_op())
  // Rejection step.
  let rejected = sender.send("req-4", (term_decision.state_after(), Confirm))
  assert_eq(rejected, Err(OrderRejection::AlreadyClosed))
  assert_eq(trace, [
    "before:req-1", "after:req-1:ok", "before:req-2", "after:req-2:ok", "before:req-3",
    "after:req-3:ok", "before:req-4", "after:req-4:err",
  ])
}

///|
test "publish_events_sync delivers StoredEvent array in order and handles empty or failing topics" {
  let stream_id = @eventing.StreamId("order-sync")
  let v1 = @eventing.StreamVersion::first()
  let v2 = v1.next()
  let gp1 = @eventing.GlobalPosition::first()
  let gp2 = gp1.next()
  let ev1 = @eventing.StoredEvent(
    event_id=@eventing.EventId("ev-1"),
    stream_id~,
    stream_version=v1,
    global_position=gp1,
    event_type=@eventing.EventType("order.placed"),
    recorded_at=@eventing.Timestamp::zero(),
    data=OrderEvent::Placed(item="book"),
  )
  let ev2 = @eventing.StoredEvent(
    event_id=@eventing.EventId("ev-2"),
    stream_id~,
    stream_version=v2,
    global_position=gp2,
    event_type=@eventing.EventType("order.confirmed"),
    recorded_at=@eventing.Timestamp::zero(),
    data=OrderEvent::Confirmed,
  )
  let seen : Array[(String, Int64, OrderEvent)] = []
  let topic : @lander_mediator.Topic[String, @eventing.StoredEvent[OrderEvent]] = @lander_mediator.topic((
      ctx,
      stored,
    ) => seen.push((ctx, stored.stream_version().to_int64(), stored.data())),
  )
  // Empty array does not invoke topic.
  @eventing_mediator.publish_events_sync(topic, "ctx-0", [])
  assert_eq(seen, [])
  // Non-empty array publishes in exact order.
  @eventing_mediator.publish_events_sync(topic, "ctx-1", [ev1, ev2])
  assert_eq(seen, [("ctx-1", 1L, Placed(item="book")), ("ctx-1", 2L, Confirmed)])
  // Handler failure propagates as MediatorError::PublishFailed.
  let failing_topic : @lander_mediator.Topic[
    Unit,
    @eventing.StoredEvent[OrderEvent],
  ] = @lander_mediator.topic((_, _) => raise SubscriberBoom("down"))
  let err = try {
    @eventing_mediator.publish_events_sync(failing_topic, (), [ev1])
    None
  } catch {
    e => Some(e)
  }
  guard err
    is Some(@lander_mediator.MediatorError::PublishFailed(handlers=1, ..)) else {
    fail("expected PublishFailed")
  }
}

///|
test "reject_on_domain_rejection_sync maps Rejected and preserves Accepted and NoOp" {
  let stream_id = @eventing.StreamId("order-mw")
  let stored = @eventing.StoredEvent(
    event_id=@eventing.EventId("ev-1"),
    stream_id~,
    stream_version=@eventing.StreamVersion::first(),
    global_position=@eventing.GlobalPosition::first(),
    event_type=@eventing.EventType("order.placed"),
    recorded_at=@eventing.Timestamp::zero(),
    data=OrderEvent::Placed(item="pen"),
  )
  let sender : @lander_mediator.Sender[
    Unit,
    @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
    @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
  ] = @lander_mediator.sender((_, outcome) => outcome).use_(
    @eventing_mediator.reject_on_domain_rejection_sync(format_order_rejection),
  )
  let accepted : @eventing.CommandOutcome[
    OrderState,
    OrderEvent,
    OrderRejection,
  ] = @eventing.CommandOutcome::Accepted(state=Open(items=["pen"]), events=[
    stored,
  ])
  assert_eq(sender.send((), accepted), accepted)
  let noop : @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection] = @eventing.CommandOutcome::NoOp(
    state=Empty,
  )
  assert_eq(sender.send((), noop), noop)
  let rejected : @eventing.CommandOutcome[
    OrderState,
    OrderEvent,
    OrderRejection,
  ] = @eventing.CommandOutcome::Rejected(
    rejection=OrderRejection::AlreadyClosed,
  )
  let err = try {
    ignore(sender.send((), rejected))
    None
  } catch {
    e => Some(e)
  }
  guard err is Some(@lander_mediator.MediatorError::Rejected(reason~)) else {
    fail("expected MediatorError::Rejected")
  }
  assert_eq(reason, "order already closed")
}

///|
test "MediatorBridgeError::message uses typed metadata and omits untrusted cause secrets" {
  let clock = @eventing_testing.FakeClock(initial=@eventing.Timestamp::zero())
  let store = @eventing_memory.InMemoryEventStore(clock=clock.clock())
  let ids = @eventing_testing.SequentialIdGenerator(prefix="ev")
  let runner = @eventing.DeciderRunner(
    store~,
    decider=order_decider(),
    codec=order_codec(),
    id_generator=ids.id_generator(),
  )
  let sync_topic : @lander_mediator.Topic[
    Unit,
    @eventing.StoredEvent[OrderEvent],
  ] = @lander_mediator.topic((_, _) => {
    raise SubscriberBoom("secret-bearer-token-999")
  })
  let topic = @mediator_async.Topic::from_sync(sync_topic)
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(topic),
  )
  let stream_id = @eventing.StreamId("order-sec")
  let cmd = @eventing_mediator.StreamCommand::new(
    stream_id~,
    command=OrderCommand::Place(item="chair", extras=["cover"]),
  )
  let err = try {
    ignore(@eventing_testing.run_async_now(() => sender.send((), cmd)))
    None
  } catch {
    e => Some(e)
  }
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
  assert_eq(failure.committed_count(), 2)
  assert_eq(failure.failed_event_index(), 0)
  assert_eq(last_version.to_int64(), 2L)
  guard cause is @lander_mediator.MediatorError::PublishFailed(handlers=1, ..) else {
    fail("expected wrapped PublishFailed cause")
  }
  let msg = bridge_err.message()
  assert_true(msg.contains("order-sec"))
  assert_true(msg.contains("index 0"))
  assert_true(msg.contains("2 events"))
  assert_true(msg.contains("last version 2"))
  assert_false(msg.contains("secret-bearer-token-999"))
}
