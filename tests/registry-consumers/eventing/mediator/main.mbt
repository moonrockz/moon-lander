///|
enum Cmd {
  Inc
}

///|
enum Ev {
  IncEvent
}

///|
enum Rej {
  Blocked
}

///|
fn main raise {
  let decider : @eventing.Decider[Cmd, Int32, Ev, Rej] = @eventing.Decider(
    initial=0,
    decide=(cmd, state) => {
      match cmd {
        Inc => if state < 10 { Ok([IncEvent]) } else { Err(Blocked) }
      }
    },
    evolve=(state, _ev) => state + 1,
  )
  let step_sender = @eventing_mediator.decider_step_sender(decider)
  let outcome = step_sender.send((), (0, Inc))
  guard outcome is Ok(decision) && decision.state_after() == 1 else {
    abort("unexpected decider_step_sender outcome")
  }
  let cmd = @eventing_mediator.StreamCommand::new(
    stream_id=@eventing.StreamId("counter-1"),
    command=Inc,
  )
  assert_eq(cmd.stream_id().as_string(), "counter-1")
  let topic : @lander_mediator_async.Topic[Unit, @eventing.StoredEvent[Ev]] = @lander_mediator_async.topic((
      _,
      _,
    ) => (),
  )
  let publisher = @eventing_mediator.EventPublisher::per_event(topic)
  assert_eq(
    publisher.failure_policy(),
    @eventing_mediator.PublishFailurePolicy::PropagateError,
  )
  let rejecting_base : @lander_mediator.Sender[
    Unit,
    Unit,
    @eventing.CommandOutcome[Int32, Ev, Rej],
  ] = @lander_mediator.sender((_, _) => {
    @eventing.CommandOutcome::Rejected(rejection=Blocked)
  })
  let rejecting = rejecting_base.use_(
    @eventing_mediator.reject_on_domain_rejection_sync(_ => "blocked"),
  )
  let rejected : Result[@eventing.CommandOutcome[Int32, Ev, Rej], Error] = Ok(
    rejecting.send((), ()),
  ) catch {
    err => Err(err)
  }
  guard rejected is Err(@lander_mediator.MediatorError::Rejected(_)) else {
    abort("expected MediatorError::Rejected")
  }
  println("ok")
}
