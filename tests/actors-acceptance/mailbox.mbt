///|
fn ms(count : Int32) -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::millis(count) catch {
    _ => panic()
  }
}

///|
fn one() -> @actors.MailboxPolicy {
  Bounded(@actors.MailboxCapacity::from_int(1)) catch {
    _ => panic()
  }
}

///|
pub async fn mailbox_receive_order_three_receives_give_a_b_and_c() -> Unit {
  let three = @actors.scope(scope => {
    let actor = scope.spawn(_ => {
      @actors.receive()
      .zip(@actors.receive())
      .zip_with(@actors.receive(), (pair, c) => [pair.0, pair.1, c])
    })
    actor.send("A")
    actor.send("B")
    actor.send("C")
    actor.join()
  })
  assert_eq(three, ["A", "B", "C"])
}

///|
pub async fn mailbox_timeout_preserves_the_mailbox_a_later_message_is_the_next_receive() -> Unit {
  let expired : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let log = @actors.scope(scope => {
    let actor = scope.spawn(_ => {
      @actors.receive()
      .within(ms(10), on_timeout=() => @actors.done("expired"))
      .bind(first => {
        expired.put(())
        @actors.receive().map(second => [first, second])
      })
    })
    expired.get()
    actor.send("message")
    actor.join()
  })
  assert_eq(log, ["expired", "message"])
}

///|
pub async fn mailbox_poll_after_close_a_poll_on_a_closed_empty_mailbox_continues_as_closed() -> Unit {
  let polled = @actors.poll(on_empty=() => @actors.done("empty")).on_closed(() => {
    @actors.done("closed")
  })
  assert_eq(@actors.run_test(polled, [], at_end=Close).result(), Some("closed"))
}

///|
pub async fn mailbox_skip_an_earlier_message_select_b_then_receive_a_and_c() -> Unit {
  let log = @actors.scope(scope => {
    let actor = scope.spawn(_ => {
      @actors.select(message => {
        if message == "B" {
          Some(message)
        } else {
          None
        }
      })
      .zip(@actors.receive())
      .zip_with(@actors.receive(), (pair, c) => [pair.0, pair.1, c])
    })
    actor.send("A")
    actor.send("B")
    actor.send("C")
    actor.join()
  })
  assert_eq(log, ["B", "A", "C"])
}

///|
pub async fn mailbox_non_matches_still_occupy_capacity_and_a_timed_select_keeps_them() -> Unit {
  let log = @actors.scope(scope => {
    let actor = scope.spawn(mailbox=one(), _ => {
      @actors.select(message => {
        if message == "match" {
          Some(message)
        } else {
          None
        }
      })
      .within(ms(20), on_timeout=() => @actors.done("expired"))
      .zip(@actors.receive())
      .zip_with(@actors.receive(), (pair, last) => [pair.0, pair.1, last])
    })
    actor.send("skip")
    assert_eq(actor.try_send("match"), Full)
    with_group(group => {
      // This send waits until the timed select ends and the actor takes "skip".
      group.spawn_bg(() => actor.send("match"))
      actor.join()
    })
  })
  assert_eq(log, ["expired", "skip", "match"])
}

///|
pub async fn mailbox_full_mailbox_the_producer_waits_until_the_actor_takes_the_queued_message() -> Unit {
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let events = []
  @actors.scope(scope => {
    let actor = scope.start((), mailbox=one(), (_, _ : Int32) => {
      started.put(())
      gate.get()
      Continue(())
    })
    actor.send(1)
    started.get()
    actor.send(2)
    with_group(group => {
      group.spawn_bg(() => {
        actor.send(3)
        events.push("admitted")
      })
      @runtime.pause()
      events.push("waiting")
      gate.put(())
    })
    gate.put(())
    gate.put(())
  })
  assert_eq(events, ["waiting", "admitted"])
}

///|
pub async fn mailbox_unbounded_opt_in_more_than_128_messages_without_a_wait() -> Unit {
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @actors.scope(scope => {
    let actor = scope.start((), mailbox=Unbounded, (_, _ : Int32) => {
      gate.get()
      Continue(())
    })
    for value in 0..<200 {
      assert_eq(actor.try_send(value), Accepted)
    }
    for _ in 0..<200 {
      gate.put(())
    }
  })
}

///|
pub async fn mailbox_reenqueue_keeps_fifo_order_b_then_c() -> Unit {
  let log = @actors.scope(scope => {
    let actor = scope.spawn(context => {
      @actors.receive().bind(a => {
        ignore(context.reenqueue("C"))
        @actors.receive().zip_with(@actors.receive(), (b, c) => [a, b, c])
      })
    })
    actor.send("A")
    actor.send("B")
    actor.join()
  })
  assert_eq(log, ["A", "B", "C"])
}

///|
pub async fn mailbox_unit_test_of_a_protocol_the_test_runner_keeps_the_noise_in_order() -> Unit {
  let receive = @actors.select(message => {
    if message == "hello" {
      Some(1)
    } else {
      None
    }
  }).zip_with(
    @actors.select(message => if message == "pin" { Some(2) } else { None }),
    (a, b) => a + b,
  )
  let run = @actors.run_test(receive, ["noise", "pin", "hello", "noise"])
  assert_eq(run.result(), Some(3))
  assert_eq(run.remaining(), ["noise", "noise"])
}
