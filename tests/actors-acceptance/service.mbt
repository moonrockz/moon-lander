///|
priv struct Store {
  mut items : Int32
}

///|
#derive(Debug)
suberror Denied {
  Denied
}

///|
pub async fn service_heterogeneous_return_types_an_int_and_a_string_from_one_service() -> Unit {
  @actors.scope(scope => {
    let store = scope.create({ items: 2, })
    let count : Int32 = store.ask(s => s.items)
    let text : String = store.ask(s => "\{s.items} items")
    assert_eq((count, text), (2, "2 items"))
  })
}

///|
pub async fn service_ask_error_permits_later_calls_the_next_call_sees_the_change() -> Unit {
  @actors.scope(scope => {
    let store = scope.create({ items: 2, })
    let outcome = try {
      store.ask(s => {
        s.items = 0
        raise Denied
      })
      "answered"
    } catch {
      Denied => "denied"
      _ => "other"
    }
    assert_eq(outcome, "denied")
    assert_eq(store.ask(s => s.items), 0)
  })
}

///|
pub async fn service_tell_failure_reaches_owner_the_service_ends_cleans_up_and_fails_the_scope() -> Unit {
  let log = []
  let never : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let outcome = try {
    @actors.scope(scope => {
      let store = scope.create({ items: 0, }, on_stop=() => log.push("cleanup"))
      store.tell(_ => raise Denied)
      never.get()
    })
    "returned"
  } catch {
    Denied => "denied"
    _ => "other"
  }
  assert_eq((outcome, log), ("denied", ["cleanup"]))
}

///|
pub async fn service_close_a_service_with_queued_calls_the_queued_caller_wakes_with_closed() -> Unit {
  let started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let outcomes = @actors.scope(scope => {
    let store = scope.create({ items: 0, })
    with_group(group => {
      let running = group.spawn(() => {
        store.ask(s => {
          started.put(())
          gate.get()
          s.items += 1
          s.items
        })
      })
      started.get()
      let queued = group.spawn(() => {
        try {
          ignore(store.ask(s => s.items))
          "answered"
        } catch {
          @actors.Closed(_) => "closed"
          _ => "other"
        }
      })
      @runtime.pause()
      store.close()
      let queued = queued.wait()
      gate.put(())
      [queued, "running \{running.wait()}"]
    })
  })
  assert_eq(outcomes, ["closed", "running 1"])
}

///|
pub async fn service_no_explicit_reply_plumbing_a_doubling_responder_answers_42() -> Unit {
  @actors.scope(scope => {
    let doubler = scope.respond(value => value * 2)
    assert_eq(doubler.ask(21), 42)
  })
}

///|
pub async fn service_expected_rejection_an_error_value_goes_to_the_caller_and_the_next_request_works() -> Unit {
  @actors.scope(scope => {
    let checker = scope.respond((value : Int32) => {
      if value < 0 {
        Err("negative")
      } else {
        Ok(value)
      }
    })
    assert_eq(checker.ask(-1), Err("negative"))
    assert_eq(checker.ask(5), Ok(5))
  })
}
