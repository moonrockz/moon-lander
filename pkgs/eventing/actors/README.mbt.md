# Eventing Actors Bridge

Package: `moonrockz/moon-lander-eventing/actors`

Typed actor bridges for `moonrockz/eventing` over `moonrockz/moon-lander-actors`.
This package keeps strict subpackage isolation: it imports only the root
`moonrockz/moon-lander-eventing` package, `moonrockz/moon-lander-core`,
`moonrockz/moon-lander-actors`, and `moonrockz/eventing`. It builds on all four
targets (`wasm`, `wasm-gc`, `js`, and `native`).

## Warm single-writer `DeciderActor`

Spawn one `DeciderActor` per `StreamId` to hydrate state once at startup,
serialize commands through its mailbox, answer `state()` from warm memory, and
re-hydrate automatically on optimistic concurrency conflicts:

```mbt check
///|
#cfg(not(target="wasm-gc"))
#derive(Eq, Debug)
enum CounterCommand {
  Increment(Int32)
  Finish
}

///|
#cfg(not(target="wasm-gc"))
#derive(Eq, Debug)
enum CounterEvent {
  Incremented(Int32)
  Finished
}

///|
#cfg(not(target="wasm-gc"))
#derive(Eq, Debug)
enum CounterState {
  Open(Int32)
  Closed(Int32)
}

///|
#cfg(not(target="wasm-gc"))
#derive(Eq, Debug)
enum CounterRejection {
  AlreadyClosed
}

///|
#cfg(not(target="wasm-gc"))
fn counter_decider() -> @eventing.Decider[
  CounterCommand,
  CounterState,
  CounterEvent,
  CounterRejection,
] {
  @eventing.Decider(
    initial=Open(0),
    decide=(cmd, state) => {
      match (cmd, state) {
        (Increment(delta), Open(_)) => Ok([Incremented(delta)])
        (Finish, Open(_)) => Ok([Finished])
        (_, Closed(_)) => Err(AlreadyClosed)
      }
    },
    evolve=(state, event) => {
      match (state, event) {
        (Open(total), Incremented(delta)) => Open(total + delta)
        (Open(total), Finished) => Closed(total)
        (other, _) => other
      }
    },
    is_terminal=state => state is Closed(_),
  )
}

///|
#cfg(not(target="wasm-gc"))
fn counter_codec() -> @eventing.EventCodec[CounterEvent] {
  let inc_type = @eventing.EventType("counter.incremented") catch {
    _ => panic()
  }
  let fin_type = @eventing.EventType("counter.finished") catch { _ => panic() }
  @eventing.EventCodec(
    encode=event => {
      match event {
        Incremented(delta) =>
          @eventing.EncodedEvent(
            event_type=inc_type,
            payload=@eventing.Payload::Json(
              @json.Json::number(delta.to_double()),
            ),
          )
        Finished =>
          @eventing.EncodedEvent(
            event_type=fin_type,
            payload=@eventing.Payload::Json(@json.Json::null()),
          )
      }
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("counter.incremented", @eventing.Payload::Json(Number(n, ..))) =>
          Incremented(n.to_int())
        ("counter.finished", _) => Finished
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
#cfg(not(target="wasm-gc"))
fn counter_ids() -> @eventing.IdGenerator {
  let n = Ref(0)
  @eventing.IdGenerator(() => {
    n.val += 1
    @eventing.EventId("cnt-\{n.val}") catch {
      _ => panic()
    }
  })
}

///|
#cfg(not(target="wasm-gc"))
async test "warm DeciderActor executes commands and stops on terminal state" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let stream_id = @eventing.StreamId("counter-1")
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id~,
      store~,
      decider=counter_decider(),
      codec=counter_codec(),
      id_generator=counter_ids(),
      terminal_behavior=@eventing_actors.TerminalBehavior::StopAfterReply,
    )
    ignore(actor.execute(Increment(3)))
    assert_eq(actor.state(), Open(3))
    let outcome = actor.execute(Finish)
    assert_true(outcome.is_accepted())
    assert_eq(actor.join(), Closed(3))
  })
}
```

## Pure `decider_receive` testing

Use `decider_receive` to obtain an immutable `@actors_rt.Receive` value and
drive it directly with `@actors_rt.run_messages` or `@actors_rt.run_test`
without creating a live actor scope:

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "decider_receive runs deterministically without a scope" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let receive = @eventing_actors.decider_receive(
    stream_id=@eventing.StreamId("counter-pure"),
    store~,
    decider=counter_decider(),
    codec=counter_codec(),
    id_generator=counter_ids(),
  )
  let final_state = @actors_rt.run_messages(receive, [
    @eventing_actors.DeciderMessage::Stop,
  ])
  assert_eq(final_state, Some(Open(0)))
}
```

## Supervised `ProjectionActor` and `reactor_projection_handler`

Run a `CatchUpRunner` inside a `ProjectionActor` driven by
`ActorContext::timers()`. Tests control polling and backoff deterministically
with `@actors_rt.TestClock` and zero real sleeps. Use
`reactor_projection_handler` to adapt a pure `Reactor` into a
`ProjectionHandler` with propagated `CorrelationId` and `CausationId`:

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "ProjectionActor processes events on wake and propagates reactor lineage" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let dispatched : Array[(Int32, @eventing.EventMetadata)] = []
  let reactor : @eventing.Reactor[CounterEvent, Int32] = @eventing.Reactor(react=event => {
    match event {
      Incremented(delta) => [delta]
      Finished => []
    }
  })
  let handler = @eventing_actors.reactor_projection_handler(reactor, (
    delta,
    metadata,
  ) => dispatched.push((delta, metadata)))
  let runner = @eventing.CatchUpRunner(
    store~,
    checkpoints~,
    projection_name=@eventing.ProjectionName("counter-reactor"),
    batch_size=@eventing.BatchSize(10),
    codec=counter_codec(),
    handler~,
  )
  let clock = @actors_rt.TestClock::new()
  @actors_rt.scope(clock~, scope => {
    let proj = @eventing_actors.ProjectionActor::spawn(
      scope,
      runner,
      options=@eventing_actors.ProjectionOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_poll_on_start(false),
    )
    let corr = @eventing.CorrelationId("corr-1")
    let encoded = counter_codec().encode(Incremented(5))
    ignore(
      store.append_sync(
        @eventing.StreamId("counter-2"),
        @eventing.ExpectedVersion::NoStream,
        [
          encoded.to_proposed_event(
            event_id=@eventing.EventId("evt-1"),
            metadata=@eventing.EventMetadata(correlation_id=corr),
          ),
        ],
      ),
    )
    ignore(proj.wake())
    assert_eq(proj.status().total_events_processed().to_int(), 1)
    proj.stop()
    ignore(proj.join())
  })
  assert_eq(dispatched, [
    (
      5,
      @eventing.EventMetadata(
        correlation_id=@eventing.CorrelationId("corr-1"),
        causation_id=@eventing.CausationId("evt-1"),
      ),
    ),
  ])
}
```

## Scoped `EntityManager`

Use `EntityManager` to manage a typed group of event-sourced entities inside
one actor scope. Each caller key resolves to a `@eventing.StreamId` before
activation, equivalent keys share one activation in admission order, and
independent streams recover concurrently without holding the registry across
storage reads.

Ownership is local to one manager instance. Underlying actor handles stay
private so callers cannot send messages past idle retirement or shutdown.
Configure bounded admission with `MaxPendingPerStream`, `MaxConcurrentStarts`,
and `IdlePolicy` (default `KeepAlive`).

On graceful `stop()`, the manager closes ingress first, releases callers still
waiting for startup or retirement with `Stopped`, drains admitted operations on
active entities, cleans up any delayed startups that finish after stop begins,
and joins every owned actor before returning. Cancelling the owner scope
applies ordinary actor scope cancellation and cleanup rules.

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "EntityManager manages two independent streams with manager-local ownership" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let options = @eventing_actors.EntityManagerOptions::default()
    .with_max_pending_per_stream(@eventing_actors.MaxPendingPerStream::parse(8))
    .with_max_concurrent_starts(@eventing_actors.MaxConcurrentStarts::parse(4))
    .with_idle_policy(
      @eventing_actors.IdlePolicy::RetireAfter(
        @lander_core.TimeLimit::seconds(30),
      ),
    )
  @actors_rt.scope(scope => {
    let manager = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=(name : String) => {
        @eventing.StreamId("counter-\{name}") catch {
          _ => panic()
        }
      },
      store~,
      decider=counter_decider(),
      codec=counter_codec(),
      id_generator=counter_ids(),
      options~,
    )
    let a = manager.execute("alpha", Increment(2))
    let b = manager.execute("beta", Increment(5))
    assert_true(a.is_accepted())
    assert_true(b.is_accepted())
    assert_eq(manager.state("alpha"), Open(2))
    assert_eq(manager.state("beta"), Open(5))
    manager.stop()
  })
}
```
