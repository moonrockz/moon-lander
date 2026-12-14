///|
enum Cmd {
  Add(Int32)
}

///|
enum Ev {
  Added(Int32)
}

///|
enum Rej {
  NonPositive
}

///|
async fn demo() -> Unit {
  let added_type = @eventing.EventType("counter.added")
  let codec : @eventing.EventCodec[Ev] = @eventing.EventCodec(
    encode=ev => {
      let Added(n) = ev
      @eventing.EncodedEvent(
        event_type=added_type,
        payload=@eventing.Payload::Json(@json.Json::number(n.to_double())),
      )
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("counter.added", @eventing.Payload::Json(Number(n, ..))) =>
          Added(n.to_int())
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
  let decider : @eventing.Decider[Cmd, Int32, Ev, Rej] = @eventing.Decider(
    initial=0,
    decide=(cmd, _state) => {
      let Add(n) = cmd
      if n > 0 {
        Ok([Added(n)])
      } else {
        Err(NonPositive)
      }
    },
    evolve=(state, ev) => {
      let Added(n) = ev
      state + n
    },
  )
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
  )
  let id_counter : Ref[Int32] = Ref(0)
  let ids = @eventing.IdGenerator(() => {
    id_counter.val += 1
    @eventing.EventId("evt-\{id_counter.val}") catch {
      _ => panic()
    }
  })
  let _ = @eventing_actors.ProjectionOptions::default()
  @actors_rt.scope(scope => {
    let actor = @eventing_actors.DeciderActor::spawn(
      scope,
      stream_id=@eventing.StreamId("counter-1"),
      store~,
      decider~,
      codec~,
      id_generator=ids,
    )
    let outcome = actor.execute(Add(7))
    guard outcome is Accepted(state=7, ..) else {
      abort("expected Accepted(7)")
    }
    let current = actor.state()
    guard current == 7 else { abort("expected hydrated state 7") }
    let manager = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=(name : String) => {
        @eventing.StreamId("managed-\{name}") catch {
          _ => panic()
        }
      },
      store~,
      decider~,
      codec~,
      id_generator=ids,
      options=@eventing_actors.EntityManagerOptions::default()
        .with_max_pending_per_stream(
          @eventing_actors.MaxPendingPerStream::parse(4),
        )
        .with_max_concurrent_starts(
          @eventing_actors.MaxConcurrentStarts::parse(2),
        ),
    )
    let mgr_outcome = manager.execute("a", Add(5))
    guard mgr_outcome is Accepted(state=5, ..) else {
      abort("expected manager Accepted(5)")
    }
    guard manager.state("a") == 5 else { abort("expected manager state 5") }
    manager.stop()
  })
}
