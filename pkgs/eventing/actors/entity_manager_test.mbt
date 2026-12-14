///|
priv struct GatedEventStore {
  inner : @eventing_mem.InMemoryEventStore
  read_counts : Map[@eventing.StreamId, Int32]
  append_counts : Map[@eventing.StreamId, Int32]
  on_read : Ref[async (@eventing.StreamId, Int32) -> Unit]
  on_append : Ref[async (@eventing.StreamId, Int32) -> Unit]
}

///|
fn GatedEventStore::new() -> GatedEventStore {
  {
    inner: @eventing_mem.InMemoryEventStore(
      clock=@eventing.Clock::fixed(@eventing.Timestamp::zero()),
    ),
    read_counts: Map([]),
    append_counts: Map([]),
    on_read: Ref((_, _) => ()),
    on_append: Ref((_, _) => ()),
  }
}

///|
fn GatedEventStore::reads_for(
  self : GatedEventStore,
  stream_id : @eventing.StreamId,
) -> Int32 {
  self.read_counts.get(stream_id).unwrap_or(0)
}

///|
fn GatedEventStore::appends_for(
  self : GatedEventStore,
  stream_id : @eventing.StreamId,
) -> Int32 {
  self.append_counts.get(stream_id).unwrap_or(0)
}

///|
impl @eventing.EventStore for GatedEventStore with fn append(
  self,
  stream_id,
  expected,
  events,
  stream_type~,
) {
  let count = self.append_counts.get(stream_id).unwrap_or(0) + 1
  self.append_counts[stream_id] = count
  (self.on_append.val)(stream_id, count) catch {
    @eventing.ConcurrencyConflict(..) as e => raise e
    @eventing.DuplicateEventId(..) as e => raise e
    @eventing.CodecError(_) as e => raise e
    @eventing.InvalidStream(..) as e => raise e
    @eventing.StorageError(..) as e => raise e
    other => raise @eventing.EventStoreError::StorageError(reason="\{other}")
  }
  self.inner.append_sync(stream_id, expected, events, stream_type?)
}

///|
impl @eventing.EventStore for GatedEventStore with fn read_stream(
  self,
  stream_id,
  options~,
) {
  let count = self.read_counts.get(stream_id).unwrap_or(0) + 1
  self.read_counts[stream_id] = count
  (self.on_read.val)(stream_id, count) catch {
    @eventing.ConcurrencyConflict(..) as e => raise e
    @eventing.DuplicateEventId(..) as e => raise e
    @eventing.CodecError(_) as e => raise e
    @eventing.InvalidStream(..) as e => raise e
    @eventing.StorageError(..) as e => raise e
    other => raise @eventing.EventStoreError::StorageError(reason="\{other}")
  }
  self.inner.read_stream_sync(stream_id, options~)
}

///|
impl @eventing.EventStore for GatedEventStore with fn read_all(self, options~) {
  self.inner.read_all_sync(options~)
}

///|
impl @eventing.EventStore for GatedEventStore with fn stream_version(
  self,
  stream_id,
) {
  self.inner.stream_version_sync(stream_id)
}

///|
enum OrderAlias {
  Primary(String)
  Secondary(String)
}

///|
fn resolve_alias(alias_key : OrderAlias) -> @eventing.StreamId {
  let raw = match alias_key {
    Primary(id) | Secondary(id) => "order-\{id}"
  }
  @eventing.StreamId(raw) catch {
    _ => abort("valid stream id")
  }
}

///|
suberror TestCleanupFailure {
  Boom
}

///|
async test "EntityManager shares one startup for equivalent keys while independent streams complete first" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let stream_c = resolve_alias(Primary("C"))
  let a_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let a_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      a_entered.put(())
      a_release.get()
    }
  }
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-share"),
    )
    // Warm up stream B first.
    let warm_b = mgr.execute(Primary("B"), Place(10))
    assert_true(warm_b.is_accepted())

    @aio.with_task_group(group => {
      // Start A via Primary("A") and hold its recovery read.
      let call_a1 = group.spawn(() => mgr.execute(Primary("A"), Place(5)))
      a_entered.get()

      // Second call via equivalent alias Secondary("A") shares A's startup.
      let call_a2 = group.spawn(() => mgr.execute(Secondary("A"), AddItems(3)))

      // Warm B and cold C both complete BEFORE A resumes.
      let b_res = mgr.execute(Primary("B"), AddItems(2))
      assert_true(b_res.is_accepted())
      assert_eq(mgr.state(Primary("B")), Pending(12))

      let c_res = mgr.execute(Primary("C"), Place(9))
      assert_true(c_res.is_accepted())
      assert_eq(mgr.state(Primary("C")), Pending(9))
      assert_eq(store.reads_for(stream_c), 1)

      // Release A's read: both A calls complete in admission order with only 1 read!
      a_release.put(())
      let res_a1 = call_a1.wait()
      let res_a2 = call_a2.wait()
      assert_true(res_a1 is Accepted(state=Pending(5), ..))
      assert_true(res_a2 is Accepted(state=Pending(8), ..))
      assert_eq(store.reads_for(stream_a), 1)
      assert_eq(mgr.state(Primary("A")), Pending(8))
      assert_eq(store.reads_for(stream_a), 1)
    })
    mgr.stop()
  })

  // Reopen in a fresh manager recovers persisted state from store.
  @actors_rt.scope(scope => {
    let mgr2 = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-reopen"),
    )
    store.on_read.val = (_, _) => ()
    assert_eq(mgr2.state(Primary("A")), Pending(8))
    assert_eq(mgr2.state(Primary("B")), Pending(12))
    mgr2.stop()
  })
}

///|
async test "EntityManager clears failed startup reservation only after cleanup completes" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let read_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let fail_first_read = Ref(true)
  let cleanup_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let cleanup_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let read_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a && fail_first_read.val {
      read_entered.put(())
      read_release.get()
      raise @eventing.EventStoreError::StorageError(
        reason="transient read fail",
      )
    }
  }
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-fail"),
      on_stop=stream_id => {
        () => {
          if stream_id == stream_a && fail_first_read.val {
            cleanup_entered.put(())
            cleanup_release.get()
          }
        }
      },
    )
    @aio.with_task_group(group => {
      let c1 = group.spawn(() => {
        Ok(mgr.execute(Primary("A"), Place(1))) catch {
          err => Err(err)
        }
      })
      read_entered.get()
      let c2 = group.spawn(() => {
        Ok(mgr.execute(Secondary("A"), Place(2))) catch {
          err => Err(err)
        }
      })
      // Let the read fail; on_stop cleanup now holds the reservation.
      read_release.put(())
      cleanup_entered.get()
      // Reservation is still held while cleanup runs, so only 1 read happened.
      assert_eq(store.reads_for(stream_a), 1)
      // Release cleanup -> both waiting callers get StoreError and reservation clears.
      cleanup_release.put(())
      let r1 = c1.wait()
      let r2 = c2.wait()
      assert_true(
        r1 is Err(@eventing_actors.StoreError(stream_id~, ..)) &&
        stream_id == stream_a,
      )
      assert_true(
        r2 is Err(@eventing_actors.StoreError(stream_id~, ..)) &&
        stream_id == stream_a,
      )
    })

    // Later call retries cleanly and succeeds.
    fail_first_read.val = false
    let recovered = mgr.execute(Primary("A"), Place(4))
    assert_true(recovered is Accepted(state=Pending(4), ..))
    assert_eq(store.reads_for(stream_a), 2)
    mgr.stop()
  })
}

///|
async test "EntityManager enforces pending and concurrent-start capacity bounds without extra actors" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let stream_b = resolve_alias(Primary("B"))
  let a_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let a_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      a_entered.put(())
      a_release.get()
    }
  }
  let options = @eventing_actors.EntityManagerOptions::default()
    .with_max_pending_per_stream(@eventing_actors.MaxPendingPerStream::parse(1))
    .with_max_concurrent_starts(@eventing_actors.MaxConcurrentStarts::parse(1))
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-cap"),
      options~,
    )
    // Warm up C first so it does not require a cold start slot later.
    ignore(mgr.execute(Primary("C"), Place(1)))

    @aio.with_task_group(group => {
      let c_a1 = group.spawn(() => mgr.execute(Primary("A"), Place(2)))
      a_entered.get()

      // Second call on A hits MaxPendingPerStream(1) immediately.
      let overflow_a : Result[
        @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
        Error,
      ] = Ok(mgr.execute(Primary("A"), AddItems(1))) catch { err => Err(err) }
      assert_true(
        overflow_a
        is Err(
          @eventing_actors.CapacityReached(
            stream_id~,
            kind=@eventing_actors.PendingQueueFull(_),
          ),
        ) &&
        stream_id == stream_a,
      )

      // Cold stream B hits MaxConcurrentStarts(1) immediately with zero reads for B.
      let overflow_b : Result[
        @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
        Error,
      ] = Ok(mgr.execute(Primary("B"), Place(3))) catch { err => Err(err) }
      assert_true(
        overflow_b
        is Err(
          @eventing_actors.CapacityReached(
            stream_id~,
            kind=@eventing_actors.ConcurrentStartsFull(_),
          ),
        ) &&
        stream_id == stream_b,
      )
      assert_eq(store.reads_for(stream_b), 0)

      // Already-warm C continues unaffected.
      let warm_c = mgr.execute(Primary("C"), AddItems(4))
      assert_true(warm_c is Accepted(state=Pending(5), ..))

      a_release.put(())
      assert_true(c_a1.wait() is Accepted(state=Pending(2), ..))
    })
    mgr.stop()
  })
}

///|
async test "EntityManager removes cancelled waiter before admission and preserves committed command after timeout" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let stream_b = resolve_alias(Primary("B"))
  let a_read_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let a_read_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let b_append_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let b_append_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      a_read_entered.put(())
      a_read_release.get()
    }
  }
  store.on_append.val = (stream_id, _) => {
    if stream_id == stream_b {
      b_append_entered.put(())
      b_append_release.get()
    }
  }
  let clock = @actors_rt.TestClock::new()
  let options = @eventing_actors.EntityManagerOptions::default().with_idle_policy(
    @eventing_actors.IdlePolicy::RetireAfter(
      @lander_core.TimeLimit::millis(100),
    ),
  )
  @actors_rt.scope(clock~, scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-cancel"),
      options~,
    )
    // Part 1: Cancel waiter 1 during shared activation; waiter 2 executes alone.
    @aio.with_task_group(group => {
      let c1 = group.spawn(allow_failure=true, () => {
        ignore(mgr.execute(Primary("A"), Place(10)))
      })
      a_read_entered.get()
      let c2 = group.spawn(() => mgr.execute(Primary("A"), Place(20)))
      // Give c2 a turn to enqueue, then cancel c1 before releasing read.
      clock.advance(@lander_core.TimeLimit::millis(1))
      c1.cancel()
      clock.advance(@lander_core.TimeLimit::millis(1))
      a_read_release.put(())
      let res2 = c2.wait()
      // Only Place(20) ran; Place(10) never entered the mailbox.
      assert_true(res2 is Accepted(state=Pending(20), ..))
      assert_eq(mgr.state(Primary("A")), Pending(20))
      assert_eq(store.appends_for(stream_a), 1)
    })

    // Part 2: Caller times out AFTER admission; command still commits once and
    // entity does not retire early while in-flight.
    @aio.with_task_group(group => {
      let timed_call = group.spawn(() => {
        Ok(
          mgr.execute(
            Primary("B"),
            Place(7),
            timeout=@actors_rt.WaitPolicy::Within(
              @lander_core.TimeLimit::millis(50),
            ),
          ),
        ) catch {
          err => Err(err)
        }
      })
      b_append_entered.get()
      // Advance past BOTH the 50ms caller timeout AND the 100ms idle timeout.
      clock.advance(@lander_core.TimeLimit::millis(200))
      let res = timed_call.wait()
      assert_true(
        res is Err(@eventing_actors.TimedOut(stream_id~, ..)) &&
        stream_id == stream_b,
      )
      // Release append: commits exactly once, warm state reflects it without re-reading.
      b_append_release.put(())
      assert_eq(mgr.state(Primary("B")), Pending(7))
      assert_eq(store.appends_for(stream_b), 1)
      assert_eq(store.reads_for(stream_b), 1)
    })
    mgr.stop()
  })
}

///|
async test "EntityManager preserves metadata, conflict retry, no-op, rejection, and fan-out" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let fan_out_topic : @actors_rt.Topic[@eventing.StoredEvent[OrderEvent]] = @actors_rt.Topic::new()
  let published : Array[OrderEvent] = []
  let clock = @actors_rt.TestClock::new()
  @actors_rt.scope(clock~, scope => {
    let collector = scope.start((), (_, ev : @eventing.StoredEvent[OrderEvent]) => {
      published.push(ev.data())
      @actors_rt.Next::Continue(())
    })
    let sub = scope.subscribe(fan_out_topic, collector.to_ref().to_subject())
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-sem"),
      fan_out=@eventing_actors.EventFanOut::Topic(fan_out_topic),
    )
    let meta = @eventing.EventMetadata(
      correlation_id=@eventing.CorrelationId("corr-42"),
      causation_id=@eventing.CausationId("cause-42"),
    )
    let placed = mgr.execute(Primary("A"), Place(5), metadata=meta)
    guard placed is Accepted(events~, state=Pending(5)) else {
      fail("expected Accepted")
    }
    assert_eq(events.length(), 1)
    assert_eq(events[0].metadata(), meta)

    // External writer appends concurrently -> manager retries and wins.
    let ext_encoded = order_codec().encode(ItemsAdded(10))
    ignore(
      store.inner.append_sync(
        stream_a,
        @eventing.ExpectedVersion::Exact(@eventing.StreamVersion::first()),
        [ext_encoded.to_proposed_event(event_id=@eventing.EventId("ext-1"))],
      ),
    )
    let retried = mgr.execute(Primary("A"), AddItems(2))
    guard retried is Accepted(events=win_events, state=Pending(17)) else {
      fail("expected retried Accepted(Pending(17))")
    }
    assert_eq(win_events.length(), 1)
    assert_eq(win_events[0].data(), ItemsAdded(2))

    // NoOp and Rejected emit no fan-out and preserve warm state.
    let noop = mgr.execute(Primary("A"), NoOp)
    assert_true(noop is NoOp(state=Pending(17)))
    let rej = mgr.execute(Primary("A"), Place(1))
    assert_true(rej is Rejected(rejection=AlreadyPlaced))
    assert_eq(mgr.state(Primary("A")), Pending(17))

    clock.advance(@lander_core.TimeLimit::millis(1))
    assert_eq(published, [Placed(5), ItemsAdded(2)])
    sub.unsubscribe()
    mgr.stop()
  })
}

///|
async test "EntityManager retires idle entities and chains replacement without overlapping writers" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let active_writers = Ref(0)
  let max_writers = Ref(0)
  let stop_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let stop_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let pause_first_stop = Ref(true)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      active_writers.val += 1
      if active_writers.val > max_writers.val {
        max_writers.val = active_writers.val
      }
    }
  }
  let clock = @actors_rt.TestClock::new()
  let options = @eventing_actors.EntityManagerOptions::default().with_idle_policy(
    @eventing_actors.IdlePolicy::RetireAfter(
      @lander_core.TimeLimit::millis(100),
    ),
  )
  @actors_rt.scope(clock~, scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-idle"),
      options~,
      on_stop=stream_id => {
        () => {
          if stream_id == stream_a {
            if pause_first_stop.val {
              pause_first_stop.val = false
              stop_entered.put(())
              stop_release.get()
            }
            active_writers.val -= 1
          }
        }
      },
    )
    ignore(mgr.execute(Primary("A"), Place(1)))
    assert_eq(store.reads_for(stream_a), 1)

    // New work before idle timeout resets timer and keeps the same writer.
    clock.advance(@lander_core.TimeLimit::millis(60))
    ignore(mgr.execute(Primary("A"), AddItems(2)))
    clock.advance(@lander_core.TimeLimit::millis(60))
    assert_eq(store.reads_for(stream_a), 1)

    // Advance past 100ms idle timeout -> enters retirement cleanup.
    clock.advance(@lander_core.TimeLimit::millis(50))
    stop_entered.get()

    @aio.with_task_group(group => {
      // Command arriving during retirement waits until old actor finishes cleanup.
      let c_next = group.spawn(() => mgr.execute(Primary("A"), AddItems(5)))
      // Still only 1 read because replacement has not started yet.
      clock.advance(@lander_core.TimeLimit::millis(10))
      assert_eq(store.reads_for(stream_a), 1)

      // Release cleanup -> replacement starts cleanly with zero overlap.
      stop_release.put(())
      let res = c_next.wait()
      assert_true(res is Accepted(state=Pending(8), ..))
      assert_eq(store.reads_for(stream_a), 2)
      assert_eq(max_writers.val, 1)
    })
    mgr.stop()
  })
}

///|
async test "EntityManager graceful stop rejects ingress, drains admitted work, and cleans late startups" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let stream_b = resolve_alias(Primary("B"))
  let a_read_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let a_read_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let b_append_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let b_append_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let cleaned_streams : Array[@eventing.StreamId] = []
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      a_read_entered.put(())
      a_read_release.get()
    }
  }
  store.on_append.val = (stream_id, count) => {
    if stream_id == stream_b && count == 2 {
      b_append_entered.put(())
      b_append_release.get()
    }
  }
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-stop"),
      on_stop=stream_id => () => cleaned_streams.push(stream_id),
    )
    // Warm up B.
    ignore(mgr.execute(Primary("B"), Place(1)))

    @aio.with_task_group(group => {
      // Hold A in startup and B in an admitted command.
      let call_a = group.spawn(() => {
        Ok(mgr.execute(Primary("A"), Place(5))) catch {
          err => Err(err)
        }
      })
      a_read_entered.get()

      let call_b = group.spawn(() => mgr.execute(Primary("B"), AddItems(4)))
      b_append_entered.get()

      // Begin graceful stop.
      let stop_task = group.spawn(() => mgr.stop())

      // Startup waiter on A is released immediately with Stopped.
      let res_a = call_a.wait()
      assert_true(
        res_a is Err(@eventing_actors.Stopped(stream_id~)) &&
        stream_id == stream_a,
      )

      // New ingress is rejected immediately with Stopped.
      let late_c : Result[OrderState, Error] = Ok(mgr.state(Primary("C"))) catch {
        err => Err(err)
      }
      assert_true(late_c is Err(@eventing_actors.Stopped(_)))

      // Release B's admitted work -> completes and delivers reply!
      b_append_release.put(())
      let res_b = call_b.wait()
      assert_true(res_b is Accepted(state=Pending(5), ..))

      // Release A's delayed startup AFTER stop began -> cleaned up before stop finishes!
      a_read_release.put(())
      stop_task.wait()
    })
    assert_true(cleaned_streams.contains(stream_a))
    assert_true(cleaned_streams.contains(stream_b))
  })
}

///|
async test "EntityManager handles StopAfterReply terminal transitions and startup cleanup failures" {
  let store = GatedEventStore::new()
  let stream_t = resolve_alias(Primary("T"))
  let stream_bad = resolve_alias(Primary("BAD"))
  let fail_bad = Ref(true)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_bad && fail_bad.val {
      raise @eventing.EventStoreError::StorageError(reason="bad start")
    }
  }
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-term"),
      terminal_behavior=@eventing_actors.TerminalBehavior::StopAfterReply,
      on_stop=stream_id => {
        () => {
          if stream_id == stream_bad && fail_bad.val {
            raise TestCleanupFailure::Boom
          }
        }
      },
    )
    ignore(mgr.execute(Primary("T"), Place(3)))
    let terminal = mgr.execute(Primary("T"), Confirm)
    assert_true(terminal is Accepted(state=Confirmed(3), ..))
    // Subsequent call after StopAfterReply reactivates from persisted state cleanly.
    assert_eq(mgr.state(Primary("T")), Confirmed(3))
    assert_eq(store.reads_for(stream_t), 2)
    let after_term = mgr.execute(Primary("T"), AddItems(1))
    assert_true(after_term is Rejected(rejection=AlreadyTerminal))

    // Startup failure + cleanup failure fails BAD waiter cleanly without affecting T.
    let bad_res : Result[
      @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
      Error,
    ] = Ok(mgr.execute(Primary("BAD"), Place(1))) catch { err => Err(err) }
    assert_true(
      bad_res is Err(@eventing_actors.ActorFailed(stream_id~, ..)) &&
      stream_id == stream_bad,
    )
    // Independent stream T continues working normally.
    assert_eq(mgr.state(Primary("T")), Confirmed(3))
    mgr.stop()
  })
}

///|
async test "EntityManager respects owner scope cancellation without starting replacements" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let a_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let a_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let cleanup_ran = Ref(false)
  store.on_read.val = (stream_id, _) => {
    if stream_id == stream_a {
      a_entered.put(())
      a_release.get()
    }
  }
  let waiter_ended = Ref(false)
  @aio.with_task_group(outer => {
    let owner_task = outer.spawn(allow_failure=true, () => {
      @actors_rt.scope(scope => {
        let mgr = @eventing_actors.EntityManager::spawn(
          scope,
          resolve_key=resolve_alias,
          store~,
          decider=order_decider(),
          codec=order_codec(),
          id_generator=sequential_id_generator("em-own-cancel"),
          on_stop=_ => () => cleanup_ran.val = true,
        )
        let _ = mgr.execute(Primary("A"), Place(1)) catch {
          _ => {
            waiter_ended.val = true
            @eventing.CommandOutcome::NoOp(state=Empty)
          }
        }
      })
    })
    a_entered.get()
    owner_task.cancel()
    ignore(owner_task.wait() catch { _ => () })
  })
  assert_true(cleanup_ran.val)
  assert_eq(store.reads_for(stream_a), 1)
}

///|
async test "EntityManager distinct managers use store concurrency contract without distributed leases" {
  let store = GatedEventStore::new()
  @actors_rt.scope(scope => {
    let mgr1 = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-dist1"),
    )
    let mgr2 = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-dist2"),
    )
    assert_true(
      mgr1.execute(Primary("X"), Place(10)) is Accepted(state=Pending(10), ..),
    )
    assert_eq(mgr2.state(Primary("X")), Pending(10))
    // Manager 1 writes while manager 2 holds older warm state.
    assert_true(
      mgr1.execute(Primary("X"), AddItems(5)) is Accepted(state=Pending(15), ..),
    )
    // Manager 2's warm state does not poll manager 1, but its next command
    // hits the store concurrency conflict and retries to the winning state.
    assert_eq(mgr2.state(Primary("X")), Pending(10))
    assert_true(
      mgr2.execute(Primary("X"), AddItems(3)) is Accepted(state=Pending(18), ..),
    )
    mgr1.stop()
    mgr2.stop()
  })
}

///|
async test "EntityManager times out caller waiting on retirement without starting a replacement" {
  let store = GatedEventStore::new()
  let stream_a = resolve_alias(Primary("A"))
  let stop_entered : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let stop_release : @aqueue.Queue[Unit] = @aqueue.Queue(kind=Unbounded)
  let pause_stop = Ref(true)
  let clock = @actors_rt.TestClock::new()
  let options = @eventing_actors.EntityManagerOptions::default().with_idle_policy(
    @eventing_actors.IdlePolicy::RetireAfter(@lander_core.TimeLimit::millis(50)),
  )
  @actors_rt.scope(clock~, scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-ret-to"),
      options~,
      on_stop=stream_id => {
        () => {
          if stream_id == stream_a && pause_stop.val {
            pause_stop.val = false
            stop_entered.put(())
            stop_release.get()
          }
        }
      },
    )
    ignore(mgr.execute(Primary("A"), Place(1)))
    clock.advance(@lander_core.TimeLimit::millis(60))
    stop_entered.get()

    @aio.with_task_group(group => {
      let waiting = group.spawn(() => {
        Ok(
          mgr.execute(
            Primary("A"),
            AddItems(1),
            timeout=@actors_rt.WaitPolicy::Within(
              @lander_core.TimeLimit::millis(20),
            ),
          ),
        ) catch {
          err => Err(err)
        }
      })
      clock.advance(@lander_core.TimeLimit::millis(30))
      let res = waiting.wait()
      assert_true(
        res is Err(@eventing_actors.TimedOut(stream_id~, ..)) &&
        stream_id == stream_a,
      )
      stop_release.put(())
      clock.advance(@lander_core.TimeLimit::millis(10))
      // Timed-out waiter was removed, so no replacement activation occurred.
      assert_eq(store.reads_for(stream_a), 1)
    })
    mgr.stop()
  })
}

///|
async test "EntityManager surfaces failed cleanup on graceful stop and supports concurrent stop waiters" {
  let store = GatedEventStore::new()
  let scope_outcome : Result[Unit, Error] = try {
    @actors_rt.scope(scope => {
      let mgr = @eventing_actors.EntityManager::spawn(
        scope,
        resolve_key=resolve_alias,
        store~,
        decider=order_decider(),
        codec=order_codec(),
        id_generator=sequential_id_generator("em-bad-stop"),
        on_stop=_ => () => raise TestCleanupFailure::Boom,
      )
      ignore(mgr.execute(Primary("A"), Place(1)))
      mgr.stop()
    })
    Ok(())
  } catch {
    err => Err(err)
  }
  assert_true(scope_outcome is Err(_))

  // Clean concurrent stop waiters both succeed.
  @actors_rt.scope(scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=resolve_alias,
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_id_generator("em-dup-stop"),
    )
    ignore(mgr.execute(Primary("B"), Place(2)))
    @aio.with_task_group(group => {
      let s1 = group.spawn(() => mgr.stop())
      let s2 = group.spawn(() => mgr.stop())
      s1.wait()
      s2.wait()
    })
  })
}
