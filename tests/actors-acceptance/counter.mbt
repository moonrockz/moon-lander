///|
/// The counter of the requirement "Start an anonymous typed actor".
priv enum Counter {
  Increment
  Read(@actors.Reply[Int32])
}

///|
/// The counter handler. It waits at `gate` when one is given.
fn counter(
  gate? : @runtime.Queue[Unit],
) -> async (Int32, Counter) -> @actors.Next[Int32] {
  (state, message) => {
    match message {
      Increment => {
        if gate is Some(gate) {
          gate.get()
        }
        @actors.Continue(state + 1)
      }
      Read(reply) => {
        ignore(reply.send(state))
        @actors.Continue(state)
      }
    }
  }
}

///|
pub async fn counter_counter_with_default_settings_the_reply_is_one() -> Unit {
  let count = @actors.scope(scope => {
    let actor = scope.start(0, counter())
    actor.send(Increment)
    actor.ask(reply => Read(reply))
  })
  assert_eq(count, 1)
}

///|
pub async fn counter_concurrent_producers_the_second_handler_starts_after_the_first_ends() -> Unit {
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let count = @actors.scope(scope => {
    let actor = scope.start(0, counter(gate~))
    with_group(group => {
      group.spawn_bg(() => actor.send(Increment))
      group.spawn_bg(() => actor.send(Increment))
    })
    gate.put(())
    gate.put(())
    actor.ask(reply => Read(reply))
  })
  assert_eq(count, 2)
}

///|
pub async fn counter_independent_actors_one_actor_waits_while_another_processes() -> Unit {
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @actors.scope(scope => {
    let waiting = scope.start(0, counter(gate~))
    let other = scope.start(0, counter())
    waiting.send(Increment)
    other.send(Increment)
    assert_eq(other.ask(reply => Read(reply)), 1)
    gate.put(())
    assert_eq(waiting.ask(reply => Read(reply)), 1)
  })
}

///|
pub async fn counter_finite_actor_join_gives_the_total_and_the_actor_accepts_no_more() -> Unit {
  @actors.scope(scope => {
    let actor = scope.spawn(_ => {
      @actors.receive()
      .zip_with(@actors.receive(), (a, b) => a + b)
      .zip_with(@actors.receive(), (ab, c) => ab + c)
    })
    for value in [1, 2, 3] {
      actor.send(value)
    }
    assert_eq(actor.join(), 6)
    assert_eq(actor.try_send(4), Closed)
  })
}
