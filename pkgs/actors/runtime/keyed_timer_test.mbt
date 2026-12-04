///|
#derive(Eq, Hash)
enum TimerKey {
  Poll
  Expire
}

///|
/// A message that tells the actor what to do with its timers.
enum TimedNote {
  Tick(String)
  Text(String)
  /// Wait for the gate, then run the action with the timer table.
  Hold((@actors.Timers[TimedNote, TimerKey]) -> Unit raise)
}

///|
/// An actor that starts its timers with `begin` and writes the ticks and texts
/// to the log.
fn start_feed(
  scope : @actors.Scope,
  log : Array[String],
  gate : @aio.Queue[Unit],
  begin : (@actors.Timers[TimedNote, TimerKey]) -> Unit raise,
  mailbox~ : @actors.MailboxPolicy = @actors.MailboxPolicy::default(),
) -> @actors.Actor[TimedNote, Unit] raise {
  scope.spawn(mailbox~, context => {
    let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
    begin(timers)
    @actors.receive_all(message => {
      match message {
        Tick(text) | Text(text) => log.push(text)
        Hold(action) => {
          gate.get()
          action(timers)
        }
      }
    })
  })
}

///|
fn every(count : Int32) -> @actors.Schedule {
  @actors.Schedule::fixed_delay(secs(count))
}

///|
fn text_of(message : TimedNote) -> String? {
  match message {
    Text(text) => Some(text)
    Tick(_) | Hold(_) => None
  }
}

///|
async test "TIMER-1: a single and a repeated timer send to their actor" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    start_feed(scope, log, new_gate(), timers => {
      timers.start_repeated(Poll, every(2), Tick("poll"))
      timers.start_single(Expire, secs(5), Tick("expire"))
    })
    |> ignore
    clock.advance(secs(7))
  })
  assert_eq(log, ["poll", "poll", "expire", "poll"])
}

///|
async test "TIMER-1: a start with the same key replaces the timer" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    start_feed(scope, log, new_gate(), timers => {
      timers.start_single(Poll, secs(5), Tick("five"))
      timers.start_single(Poll, secs(2), Tick("two"))
      timers.start_single(Expire, secs(3), Tick("other key"))
    })
    |> ignore
    clock.advance(secs(10))
  })
  assert_eq(log, ["two", "other key"])
}

///|
async test "TIMER-1: a queued tick of a replaced timer never arrives" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let feed = start_feed(scope, log, gate, timers => {
      timers.start_repeated(Poll, every(1), Tick("old"))
    })
    feed.send(
      Hold(timers => timers.start_repeated(Poll, every(3), Tick("new"))),
    )
    clock.advance(secs(4))
    // Four old ticks wait behind the actor.
    assert_eq(feed.queued_count(), 4)
    feed.send(Text("a"))
    gate.put(())
    clock.advance(secs(7))
  })
  assert_eq(log, ["a", "new", "new"])
}

///|
async test "TIMER-1: a queued message of a cancelled timer never arrives, and the others keep their order" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let feed = start_feed(scope, log, gate, timers => {
      timers.start_single(Expire, secs(2), Tick("shutdown"))
      timers.start_single(Poll, secs(3), Tick("poll"))
    })
    feed.send(Hold(timers => timers.cancel(Expire)))
    clock.advance(secs(1))
    feed.send(Text("a"))
    clock.advance(secs(1))
    feed.send(Text("b"))
    clock.advance(secs(1))
    assert_eq(feed.queued_count(), 4)
    gate.put(())
    clock.advance(secs(10))
  })
  assert_eq(log, ["a", "b", "poll"])
}

///|
async test "TIMER-1: a cancel of a key without a timer does nothing" {
  let clock = @actors.TestClock::new()
  let log = []
  @actors.scope(clock~, scope => {
    start_feed(scope, log, new_gate(), timers => {
      timers.cancel(Poll)
      timers.start_single(Poll, secs(1), Tick("one"))
      timers.cancel(Expire)
    })
    |> ignore
    clock.advance(secs(1))
  })
  assert_eq(log, ["one"])
}

///|
async test "TIMER-1: a waiting select stays correct when an earlier stale message leaves" {
  let clock = @actors.TestClock::new()
  let table : Ref[@actors.Timers[TimedNote, TimerKey]?] = Ref(None)
  let result = @actors.scope(clock~, scope => {
    let feed = scope.spawn(context => {
      let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
      timers.start_repeated(Poll, every(1), Tick("old"))
      table.val = Some(timers)
      @actors.select(text_of)
      .zip(@actors.select(text_of))
      .bind(texts => {
        let queued = context.queued_count()
        @actors.done((texts, queued))
      })
    })
    // The select skips three ticks and waits.
    clock.advance(secs(3))
    assert_eq(feed.queued_count(), 3)
    table.val.unwrap().cancel(Poll)
    assert_eq(feed.queued_count(), 0)
    feed.send(Text("a"))
    feed.send(Text("b"))
    feed.join()
  })
  assert_eq(result, (("a", "b"), 0))
}

///|
async test "TIMER-1: a cancel during a waiting select frees the space of a full mailbox" {
  let clock = @actors.TestClock::new()
  let table : Ref[@actors.Timers[TimedNote, TimerKey]?] = Ref(None)
  let result = @actors.scope(clock~, scope => {
    let feed = scope.spawn(mailbox=capacity(1), context => {
      let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
      timers.start_single(Poll, secs(1), Tick("old"))
      table.val = Some(timers)
      @actors.select(text_of)
    })
    clock.advance(secs(1))
    @aio.with_task_group(group => {
      // The skipped tick fills the mailbox, so this producer waits.
      group.spawn_bg(() => feed.send(Text("wanted")))
      clock.advance(secs(1))
      assert_eq(feed.queued_count(), 1)
      table.val.unwrap().cancel(Poll)
    })
    feed.join()
  })
  assert_eq(result, "wanted")
}

///|
async test "TIMER-1: a selector that cancels the timer of its message does not get it" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let result = @actors.scope(clock~, scope => {
    let feed = scope.spawn(context => {
      let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
      timers.start_repeated(Poll, every(1), Tick("tick"))
      @actors.done(())
      .bind(_ => {
        gate.get()
        @actors.select(message => {
          match message {
            Tick(text) => {
              timers.cancel(Poll)
              Some(text)
            }
            Text(text) => Some(text)
            Hold(_) => None
          }
        })
      })
      .zip(@actors.poll(on_empty=() => @actors.done(Text("empty"))))
    })
    clock.advance(secs(2))
    feed.send(Text("a"))
    feed.send(Text("b"))
    gate.put(())
    feed.join()
  })
  guard result is ("a", Text("b")) else { fail("wrong messages") }
}

///|
async test "TIMER-1: a selector error after a cancel removes the stale messages" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let queued = @actors.scope(clock~, scope => {
    let feed = scope.spawn(context => {
      let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
      timers.start_repeated(Poll, every(1), Tick("tick"))
      let failing : @actors.Receive[TimedNote, Int32] = @actors.select(message => {
        if message is Text(_) {
          timers.cancel(Poll)
          raise Failure::Failure("bad text")
        }
        None
      })
      @actors.done(())
      .bind(_ => {
        gate.get()
        failing
      })
      .recover(_ => @actors.done(context.queued_count()))
    })
    clock.advance(secs(2))
    feed.send(Text("a"))
    clock.advance(secs(1))
    gate.put(())
    feed.join()
  })
  // Only the text that made the selector fail stays.
  assert_eq(queued, 1)
}

///|
async test "TIMER-1: a send_after message stays after its cancel" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let feed = start_feed(scope, log, gate, timers => {
      timers.start_single(Poll, secs(1), Tick("keyed"))
    })
    let timer = scope.send_after(
      feed.to_ref().to_subject(),
      secs(1),
      Tick("plain"),
    )
    feed.send(
      Hold(timers => {
        timers.cancel(Poll)
        assert_eq(timer.cancel(), AlreadyFired)
      }),
    )
    clock.advance(secs(1))
    assert_eq(feed.queued_count(), 2)
    gate.put(())
    clock.advance(secs(1))
  })
  assert_eq(log, ["plain"])
}

///|
async test "TIMER-1: the timers of an actor stop when it ends" {
  let clock = @actors.TestClock::new()
  let events = @actors.RuntimeEvents::new()
  let log = []
  let late = Ref("not tried")
  @actors.scope(events~, clock~, scope => {
    ignore(events.subscribe(scope, event_log(log)))
    let table : Ref[@actors.Timers[TimedNote, TimerKey]?] = Ref(None)
    let feed = scope.spawn(context => {
      let timers : @actors.Timers[TimedNote, TimerKey] = context.timers()
      timers.start_single(Poll, secs(5), Tick("never"))
      timers.start_repeated(Expire, every(5), Tick("never"))
      table.val = Some(timers)
      @actors.receive()
    })
    feed.send(Text("end"))
    ignore(feed.join())
    clock.advance(secs(60))
    late.val = try {
      table.val.unwrap().start_single(Poll, secs(1), Tick("late"))
      "started"
    } catch {
      @actors.ScopeClosed => "scope closed"
      _ => "other"
    }
  })
  assert_eq(late.val, "scope closed")
  assert_eq(log.filter(text => text.contains("undelivered")), [])
}

///|
async test "TIMER-1: close gives no message of a cancelled timer, and no event reports it" {
  let clock = @actors.TestClock::new()
  let events = @actors.RuntimeEvents::new()
  let log = []
  let table : Ref[@actors.Timers[TimedNote, TimerKey]?] = Ref(None)
  let gate = new_gate()
  @actors.scope(events~, clock~, scope => {
    ignore(events.subscribe(scope, event_log(log)))
    let feed = start_feed(scope, [], gate, timers => {
      table.val = Some(timers)
      timers.start_single(Poll, secs(1), Tick("stale"))
      timers.start_single(Expire, secs(1), Tick("kept"))
    })
    feed.send(Hold(_ => ()))
    clock.advance(secs(1))
    table.val.unwrap().cancel(Poll)
    guard feed.close() is Some(pending) else { fail("no pending snapshot") }
    guard pending.messages() is [Tick("kept")] else { fail("wrong snapshot") }
    gate.put(())
    feed.join()
  })
  assert_eq(log.filter(text => text.contains("undelivered")), [])
}

///|
async test "TIMER-1: a keyed timer waits for space and is cancelled there" {
  let clock = @actors.TestClock::new()
  let gate = new_gate()
  let log = []
  @actors.scope(clock~, scope => {
    let feed = start_feed(scope, log, gate, mailbox=capacity(1), timers => {
      timers.start_single(Poll, secs(1), Tick("waits"))
      timers.start_single(Expire, secs(2), Tick("cancelled"))
    })
    feed.send(Hold(timers => timers.cancel(Expire)))
    clock.advance(limit(1))
    feed.send(Text("a"))
    clock.advance(secs(3))
    assert_eq(feed.queued_count(), 1)
    gate.put(())
    clock.advance(secs(3))
  })
  assert_eq(log, ["a", "waits"])
}

///|
async test "TIMER-1: a message that a drained actor does not admit is reported" {
  let clock = @actors.TestClock::new()
  let events = @actors.RuntimeEvents::new()
  let gate = new_gate()
  let log = []
  let texts = []
  @actors.scope(events~, clock~, scope => {
    ignore(events.subscribe(scope, event_log(log)))
    let feed = start_feed(scope, texts, gate, timers => {
      timers.start_single(Poll, secs(5), Tick("rejected"))
    })
    feed.send(Hold(_ => ()))
    clock.advance(secs(1))
    @aio.with_task_group(group => {
      group.spawn_bg(() => feed.drain())
      clock.advance(secs(5))
      gate.put(())
    })
  })
  assert_eq(texts, [])
  assert_eq(log.filter(text => text.contains("undelivered")).length(), 1)
}

///|
async test "TIMER-1: a cancel from another task is correct at the end of a batch" {
  // The runner lets other tasks run after 64 messages.
  for before in 61..<67 {
    let clock = @actors.TestClock::new()
    let gate = new_gate()
    let log = []
    @actors.scope(clock~, scope => {
      let table : Ref[@actors.Timers[TimedNote, TimerKey]?] = Ref(None)
      let feed = start_feed(scope, log, gate, timers => {
        table.val = Some(timers)
        timers.start_single(Poll, secs(1), Tick("tick"))
      })
      feed.send(Hold(_ => ()))
      for _ in 0..<before {
        feed.send(Text("text"))
      }
      clock.advance(secs(1))
      feed.send(Text("last"))
      gate.put(())
      while log.length() < before {
        @aio.pause()
      }
      let seen = log.contains("tick")
      table.val.unwrap().cancel(Poll)
      clock.advance(secs(1))
      assert_eq(log.contains("tick"), seen)
      assert_eq(log.last(), Some("last"))
    })
  }
}
