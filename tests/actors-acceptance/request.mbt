///|
/// A protocol where the actor holds one reply and answers it later.
priv enum Clerk {
  Hold(@actors.Reply[String])
  Answer(@actors.Reply[String])
  Number(@actors.Reply[Int32])
  Text(@actors.Reply[String])
  Twice(@actors.Reply[Int32])
  Leave(@actors.Reply[Int32])
}

///|
/// A clerk actor. `held` gets an acknowledgement when it holds a reply.
fn clerk(
  scope : @actors.Scope,
  held : @runtime.Queue[Unit],
  log : Array[String],
) -> @actors.Actor[Clerk, Unit] raise @actors.ActorError {
  let holding : Ref[@actors.Reply[String]?] = Ref(None)
  scope.start(0, (count, message) => {
    match message {
      Hold(reply) => {
        holding.val = Some(reply)
        held.put(())
        Continue(count)
      }
      Answer(reply) => {
        ignore(reply.send("second"))
        if holding.val is Some(first) {
          ignore(first.send("first"))
        }
        Continue(count)
      }
      Number(reply) => {
        ignore(reply.send(count))
        Continue(count + 1)
      }
      Text(reply) => {
        ignore(reply.send("count \{count}"))
        Continue(count)
      }
      Twice(reply) => {
        log.push(
          if reply.send(1) is Delivered {
            "Delivered"
          } else {
            "Expired"
          },
        )
        log.push(
          if reply.send(2) is Delivered {
            "Delivered"
          } else {
            "Expired"
          },
        )
        Continue(count)
      }
      Leave(reply) => {
        // The reply is dropped: the caller sees the end.
        ignore(reply)
        Stop
      }
    }
  })
}

///|
pub async fn request_concurrent_requests_each_caller_receives_only_its_own_reply() -> Unit {
  let held : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let replies = @actors.scope(scope => {
    let actor = clerk(scope, held, [])
    with_group(group => {
      let first = group.spawn(() => actor.ask(reply => Hold(reply)))
      held.get()
      let second = actor.ask(reply => Answer(reply))
      [first.wait(), second]
    })
  })
  assert_eq(replies, ["first", "second"])
}

///|
pub async fn request_duplicate_or_late_reply_the_duplicate_reports_expired_and_the_actor_goes_on() -> Unit {
  let held : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let log = []
  @actors.scope(scope => {
    let actor = clerk(scope, held, log)
    assert_eq(actor.ask(reply => Twice(reply)), 1)
    assert_eq(actor.ask(reply => Number(reply)), 0)
  })
  assert_eq(log, ["Delivered", "Expired"])
}

///|
pub async fn request_different_replies_in_one_protocol_an_int_and_a_string() -> Unit {
  let held : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @actors.scope(scope => {
    let actor = clerk(scope, held, [])
    let number : Int32 = actor.ask(reply => Number(reply))
    let text : String = actor.ask(reply => Text(reply))
    assert_eq((number, text), (0, "count 1"))
  })
}

///|
pub async fn request_explicit_indefinite_wait_the_ask_wakes_with_closed() -> Unit {
  let held : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let outcome = @actors.scope(scope => {
    let actor = clerk(scope, held, [])
    try {
      ignore(actor.ask(reply => Leave(reply), timeout=UntilStopped))
      "answered"
    } catch {
      @actors.Closed(_) => "closed"
      _ => "other"
    }
  })
  assert_eq(outcome, "closed")
}

///|
#derive(Debug)
suberror Fault {
  Fault
}

///|
pub async fn request_actor_fails_before_replying_every_caller_wakes_with_the_cause() -> Unit {
  let started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let ready : @runtime.Queue[@actors.ActorRef[@actors.Reply[Int32]]] = @runtime.Queue(
    kind=Unbounded,
  )
  let outcomes = with_group(group => {
    group.spawn_bg(allow_failure=true, () => {
      @actors.scope(scope => {
        let actor = scope.start((), (_, reply : @actors.Reply[Int32]) => {
          ignore(reply)
          started.put(())
          gate.get()
          raise Fault
        })
        ready.put(actor.to_ref())
        actor.join()
      })
    })
    let actor = ready.get()
    let ask = async fn() -> String {
      try {
        ignore(actor.ask(reply => reply))
        "answered"
      } catch {
        @actors.ActorFailed(_, Fault) => "failed"
        _ => "other"
      }
    }
    let first = group.spawn(ask)
    started.get()
    let second = group.spawn(ask)
    while actor.queued_count() == 0 {
      @runtime.pause()
    }
    gate.put(())
    [first.wait(), second.wait()]
  })
  assert_eq(outcomes, ["failed", "failed"])
}

///|
pub async fn request_cancel_a_caller_the_request_changes_the_state_and_its_reply_expires() -> Unit {
  let held : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @actors.scope(scope => {
    let actor = clerk(scope, held, [])
    with_group(group => {
      let caller = group.spawn(() => actor.ask(reply => Hold(reply)))
      held.get()
      caller.cancel()
    })
    // The held reply now expires; the actor still works.
    assert_eq(actor.ask(reply => Answer(reply)), "second")
    assert_eq(actor.ask(reply => Number(reply)), 0)
  })
}

///|
pub async fn request_map_an_event_to_a_protocol_the_event_enters_the_same_mailbox() -> Unit {
  @actors.scope(scope => {
    let totals = scope.start(0, (
      sum,
      message : Result[Int32, @actors.Reply[Int32]],
    ) => {
      match message {
        Ok(value) => Continue(sum + value)
        Err(reply) => {
          ignore(reply.send(sum))
          Continue(sum)
        }
      }
    })
    let events : @actors.Subject[Int32] = totals
      .to_ref()
      .to_subject()
      .contramap(value => Ok(value))
    events.send(2)
    totals.send(Ok(40))
    assert_eq(totals.ask(reply => Err(reply)), 42)
  })
}

///|
pub async fn request_ask_a_custom_destination_the_ask_returns_the_typed_response() -> Unit {
  let custom : @actors.Subject[@actors.Reply[String]] = @actors.Subject::new(
    send=reply => {
      ignore(reply.send("custom"))
      Admitted
    },
    try_send=_ => Accepted,
  )
  assert_eq(custom.ask(reply => reply), "custom")
}
