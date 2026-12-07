# Eventing Mediator Bridge

Package: `moonrockz/moon-lander-eventing/mediator`

Bridges `moonrockz/eventing` deciders, command runners, and reactors to
Moon-Lander synchronous and asynchronous mediator `Sender`, `Topic`, and
`Middleware` pipelines across all four targets (`wasm`, `wasm-gc`, `js`, and
`native`).

This subpackage imports only `moonrockz/moon-lander-eventing`,
`moonrockz/moon-lander-mediator`, `moonrockz/moon-lander-mediator/async`, and
`moonrockz/eventing`. It stays isolated from `actors`, `hosting`, and `runtime`.

## StreamCommand and pure synchronous decider steps

Pair a validated `@eventing.StreamId`, domain command, and
`@eventing.EventMetadata` in an immutable `StreamCommand`, or evaluate a pure
`@eventing.Decider` through a synchronous `@lander_mediator.Sender` with
middleware and zero I/O:

```mbt check
///|
test "immutable StreamCommand and pure decider_step_sender" {
  let stream_id = @eventing.StreamId("counter-1")
  let cmd = @eventing_mediator.StreamCommand::new(stream_id~, command=5)
  let enriched = cmd.with_metadata(
    @eventing.EventMetadata(correlation_id=@eventing.CorrelationId("corr-1")),
  )
  assert_eq(cmd.metadata(), @eventing.EventMetadata::empty())
  assert_eq(
    enriched.metadata().correlation_id(),
    Some(@eventing.CorrelationId("corr-1")),
  )
  let decider : @eventing.Decider[Int32, Int32, Int32, String] = @eventing.Decider(
    initial=0,
    decide=(delta, _state) => {
      if delta > 0 {
        Ok([delta])
      } else {
        Err("non_positive")
      }
    },
    evolve=(state, ev) => state + ev,
    is_terminal=state => state >= 10,
  )
  let sender : @lander_mediator.Sender[
    Unit,
    (Int32, Int32),
    Result[@eventing_mediator.DeciderDecision[Int32, Int32], String],
  ] = @eventing_mediator.decider_step_sender(decider)
  guard sender.send((), (4, 6)) is Ok(decision) else {
    fail("expected Ok decision")
  }
  assert_eq(decision.state_before(), 4)
  assert_eq(decision.state_after(), 10)
  assert_eq(decision.events(), [6])
  assert_true(decision.is_terminal())
}
```

## Async DeciderRunner sender, post-commit publication, and Reactor bridge

Wrap `@eventing.DeciderRunner` with `decider_sender`, publish committed
`StoredEvent` records strictly after persistence through `EventPublisher`, map
domain rejections with `reject_on_domain_rejection`, and wire reactive command
dispatch with `reactor_topic_handler` (which carries forward `CorrelationId`
and sets `CausationId` from the triggering `StoredEvent::event_id`):

> Note: In-process `Topic` publication occurs after `EventStore::append` commits
> and does not participate in the storage transaction. Use
> `PublishFailurePolicy::PropagateError` to surface publish faults as
> `MediatorBridgeError::PostCommitPublishFailed`, or
> `PublishFailurePolicy::RecordAndContinue` when a durable `CatchUpRunner` is
> authoritative.

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "decider_sender with post-commit EventPublisher and reactor_topic_handler" {
  let clock = @eventing_testing.FakeClock(initial=@eventing.Timestamp::zero())
  let store = @eventing_memory.InMemoryEventStore(clock=clock.clock())
  let ids = @eventing_testing.SequentialIdGenerator(prefix="doc")
  let decider : @eventing.Decider[String, Bool, String, String] = @eventing.Decider(
    initial=false,
    decide=(item, placed) => {
      if placed {
        Err("already_placed")
      } else {
        Ok([item])
      }
    },
    evolve=(_state, _ev) => true,
  )
  let codec : @eventing.EventCodec[String] = @eventing.EventCodec(
    encode=item => {
      @eventing.EncodedEvent(
        event_type=@eventing.EventType("item.placed") catch {
          _ => raise @eventing.CodecError::EncodeFailed(reason="bad type")
        },
        payload=@eventing.Payload::Json(@json.Json::string(item)),
      )
    },
    decode=(event_type, payload) => {
      match payload {
        Json(String(item)) => item
        _ =>
          raise @eventing.CodecError::MalformedPayload(
            event_type~,
            reason="expected json string",
          )
      }
    },
  )
  let runner = @eventing.DeciderRunner(
    store~,
    decider~,
    codec~,
    id_generator=ids.id_generator(),
  )
  let downstream : Array[@eventing_mediator.StreamCommand[String]] = []
  let target_sender : @mediator_async.Sender[
    Unit,
    @eventing_mediator.StreamCommand[String],
    Unit,
  ] = @mediator_async.sender((_, cmd) => downstream.push(cmd))
  let reactor : @eventing.Reactor[String, String] = @eventing.Reactor(react=item => {
    ["pack:\{item}"]
  })
  let target_stream = @eventing.StreamId("packing-1")
  let topic : @mediator_async.Topic[Unit, @eventing.StoredEvent[String]] = @mediator_async.topic(
    @eventing_mediator.reactor_topic_handler(
      reactor,
      route=_ => target_stream,
      sender=target_sender,
    ),
  )
  let sender = @eventing_mediator.decider_sender(
    runner,
    publish=@eventing_mediator.EventPublisher::per_event(topic),
  ).use_(@eventing_mediator.reject_on_domain_rejection(reason => reason))
  let corr = @eventing.CorrelationId("corr-doc-1")
  let outcome = sender.send(
    (),
    @eventing_mediator.StreamCommand::new(
      stream_id=@eventing.StreamId("order-1"),
      command="book",
      metadata=@eventing.EventMetadata(correlation_id=corr),
    ),
  )
  guard outcome is Accepted(events~, ..) else { fail("expected Accepted") }
  assert_eq(downstream.length(), 1)
  assert_eq(downstream[0].stream_id(), target_stream)
  assert_eq(downstream[0].command(), "pack:book")
  assert_eq(downstream[0].metadata().correlation_id(), Some(corr))
  assert_eq(
    downstream[0].metadata().causation_id(),
    Some(@eventing.CausationId(events[0].event_id().as_string())),
  )
}
```
