///|
fn secs(count : Int32) -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::seconds(count) catch {
    _ => abort("a valid count of seconds")
  }
}

///|
/// Wait for `text` on the clock of the scope and write it to the log. The
/// wait is a receive time limit, so the actor needs no message.
fn note_after(
  scope : @actors.Scope,
  log : Array[String],
  wait : @lander_core.TimeLimit,
  text : String,
) -> Unit raise {
  scope.spawn((_ : @actors.ActorContext[Unit]) => {
    @actors.receive().within(wait, on_timeout=() => {
      log.push(text)
      @actors.done(())
    })
  })
  |> ignore
}

///|
async test "CLK-1: a receive time limit ends on the test clock" {
  let clock = @actors.TestClock::new()
  let result = @actors.scope(clock~, scope => {
    let actor = scope.spawn(_ => {
      @actors.receive().within(secs(5), on_timeout=() => @actors.done("late"))
    })
    clock.advance(secs(5))
    actor.join()
  })
  assert_eq(result, "late")
}

///|
async test "CLK-1: a receive time limit does not end before its time" {
  let clock = @actors.TestClock::new()
  let result = @actors.scope(clock~, scope => {
    let actor = scope.spawn(_ => {
      @actors.receive().within(secs(5), on_timeout=() => @actors.done("late"))
    })
    clock.advance(@lander_core.TimeLimit::millis(4999))
    actor.send("in time")
    actor.join()
  })
  assert_eq(result, "in time")
}

///|
async test "CLK-1: an ask deadline ends on the test clock with a typed timeout" {
  let clock = @actors.TestClock::new()
  let outcome = Ref("no outcome")
  @actors.scope(clock~, scope => {
    let silent = scope.start([], (kept, reply : @actors.Reply[Int32]) => {
      kept.push(reply)
      @actors.Continue(kept)
    })
    scope
    .start((), (_, _ : Unit) => {
      let _ = silent.ask(reply => reply, timeout=Within(secs(10))) catch {
        @actors.TimedOut(limit) => {
          outcome.val = "timed out after \{limit}"
          return @actors.Stop
        }
        error => raise error
      }
      @actors.Stop
    })
    .send(())
    clock.advance(secs(9))
    assert_eq(outcome.val, "no outcome")
    clock.advance(secs(1))
    assert_eq(outcome.val, "timed out after 10s")
  })
}

///|
async test "CLK-1: a cleanup limit ends on the test clock" {
  let clock = @actors.TestClock::new()
  let never : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let outcome = try {
    @actors.scope(clock~, scope => {
      let actor = scope.start(
        (),
        (_, _ : Unit) => @actors.Stop,
        on_stop=() => never.get(),
        cleanup_limit=secs(60),
      )
      actor.send(())
      clock.advance(secs(59))
      assert_true(actor.status() is Closing)
      clock.advance(secs(1))
      actor.join()
    })
    "clean"
  } catch {
    @actors.CleanupTimedOut(limit~, ..) => "timed out after \{limit}"
    error => raise error
  }
  assert_eq(outcome, "timed out after 1m")
}

///|
async test "CLK-1: the actors of a child scope use the same test clock" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let parent = scope.spawn((context : @actors.ActorContext[Unit]) => {
      note_after(context.scope(), log, secs(3), "child")
      @actors.receive()
    })
    clock.advance(secs(3))
    assert_eq(log, ["child"])
    parent.send(())
    parent.join()
  })
}

///|
async test "CLK-2: waits end in deadline order, with ties in start order" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    note_after(scope, log, secs(3), "three")
    note_after(scope, log, secs(1), "one, first")
    note_after(scope, log, secs(2), "two")
    note_after(scope, log, secs(1), "one, second")
    note_after(scope, log, secs(1), "one, third")
    note_after(scope, log, secs(6), "six")
    clock.advance(secs(5))
  })
  assert_eq(log, ["one, first", "one, second", "one, third", "two", "three"])
}

///|
async test "CLK-2: nothing ends without an advance, also when every task waits" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    note_after(scope, log, @lander_core.TimeLimit::millis(1), "early")
    // Real time passes, and the scheduler runs many rounds.
    @aio.sleep(20)
    for _ in 0..<200 {
      @aio.pause()
    }
    assert_eq(log, [])
    clock.advance(@lander_core.TimeLimit::millis(1))
    assert_eq(log, ["early"])
  })
}

///|
async test "CLK-2: one advance also ends the waits that its effects start" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    scope.spawn((_ : @actors.ActorContext[Unit]) => {
      let mark = text => {
        log.push(text)
        @actors.done(())
      }
      @actors.receive()
      .within(secs(2), on_timeout=() => mark("first at 2"))
      .then(
        @actors.receive().within(secs(2), on_timeout=() => mark("then at 4")),
      )
      .then(
        @actors.receive().within(secs(2), on_timeout=() => mark("then at 6")),
      )
    })
    |> ignore
    note_after(scope, log, secs(3), "other at 3")
    clock.advance(secs(5))
  })
  // The second wait starts at two seconds and ends at four, not at five.
  assert_eq(log, ["first at 2", "other at 3", "then at 4"])
}

///|
async test "CLK-2: a long chain of actors settles before the next wait ends" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    // Each actor hands the message to the next one after some async work. The
    // chain takes far more scheduler rounds than one quiet period.
    let mut next : @actors.ActorRef[Int32] = scope
      .start((), (_, hops : Int32) => {
        log.push("chain after \{hops} hops")
        @actors.Continue(())
      })
      .to_ref()
    for _ in 0..<40 {
      let target = next
      next = scope
        .start((), (_, hops : Int32) => {
          for _ in 0..<5 {
            @aio.pause()
          }
          target.send(hops + 1)
          @actors.Continue(())
        })
        .to_ref()
    }
    let first = next
    scope.spawn((_ : @actors.ActorContext[Unit]) => {
      @actors.receive()
      .within(secs(1), on_timeout=() => @actors.done(()))
      .bind(_ => {
        first.send(0)
        @actors.done(())
      })
    })
    |> ignore
    note_after(scope, log, @lander_core.TimeLimit::millis(1001), "next wait")
    clock.advance(secs(2))
  })
  assert_eq(log, ["chain after 40 hops", "next wait"])
}

///|
async test "CLK-2: a wait that ended by a message does not end again" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    let actor = scope.spawn(_ => {
      @actors.receive()
      .within(secs(5), on_timeout=() => @actors.done("late"))
      .zip(@actors.receive())
    })
    actor.send("a")
    clock.advance(secs(10))
    actor.send("b")
    let (first, second) = actor.join()
    log.push(first)
    log.push(second)
  })
  assert_eq(log, ["a", "b"])
}

///|
async test "CLK-2: two advances at the same time run one after the other" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    note_after(scope, log, secs(1), "one")
    note_after(scope, log, secs(3), "three")
    note_after(scope, log, secs(5), "five")
    @aio.with_task_group(group => {
      group.spawn_bg(() => {
        clock.advance(secs(2))
        log.push("first advance")
      })
      group.spawn_bg(() => {
        clock.advance(secs(2))
        log.push("second advance")
      })
    })
  })
  assert_eq(log, ["one", "first advance", "three", "second advance"])
}
