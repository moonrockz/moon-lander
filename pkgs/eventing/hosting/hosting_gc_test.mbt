///|
priv enum GcEvent {
  Created(String)
}

///|
fn gc_codec() -> @eventing.EventCodec[GcEvent] {
  let created_type = @eventing.EventType("Created") catch { _ => panic() }
  @eventing.EventCodec(
    encode=event => {
      let Created(id) = event
      @eventing.EncodedEvent(
        event_type=created_type,
        payload=@eventing.Payload::Json(@json.Json::string(id)),
      )
    },
    decode=(event_type, payload) => {
      match payload {
        @eventing.Payload::Json(@json.Json::String(id)) => Created(id)
        _ =>
          raise @eventing.CodecError::MalformedPayload(
            event_type~,
            reason="expected string",
          )
      }
    },
  )
}

///|
fn append_gc_event(
  store : @eventing_mem.InMemoryEventStore,
  stream : String,
  event_id : String,
  value : String,
) -> Unit raise {
  let encoded = gc_codec().encode(Created(value))
  ignore(
    store.append_sync(
      @eventing.StreamId(stream),
      @eventing.ExpectedVersion::Any,
      [encoded.to_proposed_event(event_id=@eventing.EventId(event_id))],
    ),
  )
}

///|
priv struct GcFailingStore {
  error : @eventing.EventStoreError
  calls : Ref[Int32]
}

///|
impl @eventing.EventStore for GcFailingStore with fn append(
  self,
  _stream_id,
  _expected,
  _events,
  stream_type~,
) {
  ignore(stream_type)
  self.calls.val += 1
  raise self.error
}

///|
impl @eventing.EventStore for GcFailingStore with fn read_stream(
  self,
  _stream_id,
  options~,
) {
  ignore(options)
  self.calls.val += 1
  raise self.error
}

///|
impl @eventing.EventStore for GcFailingStore with fn read_all(self, options~) {
  ignore(options)
  self.calls.val += 1
  raise self.error
}

///|
impl @eventing.EventStore for GcFailingStore with fn stream_version(
  self,
  _stream_id,
) {
  self.calls.val += 1
  raise self.error
}

///|
test "wasm-gc virtual driver runs with_eventing, wake, runtime_clock, and immediate stop" {
  @driver.run_virtual(() => {
    let clock = @eventing_hosting.runtime_clock()
    assert_eq(clock.now().epoch_millis(), 0L)
    let store = @eventing_mem.InMemoryEventStore(clock~)
    let checkpoints = @eventing_mem.InMemoryCheckpointStore()
    let seen : Array[String] = []
    let memory = @logging.MemoryLogger::new()
    let empty_pass : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let batch_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    @eventing_hosting.with_eventing(eventing => {
      // Also verify projection_service compiles on wasm-gc.
      let base_builder : @lander_hosting.HostBuilder[Unit] = @lander_hosting.builder(
        @lander_core.AppName::parse("gc-app"),
        [],
      )
      let _ = @eventing_hosting.projection_service(
        base_builder,
        eventing,
        "gc-proj",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("gc-proj"),
            batch_size=@eventing.BatchSize(10),
            codec=gc_codec(),
            handler=@eventing.ProjectionHandler(_ => ()),
          )
        },
        logger=memory,
      )
      let runner = @eventing.CatchUpRunner(
        store~,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-worker"),
        batch_size=@eventing.BatchSize(10),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(batch => {
          for stored in batch {
            let Created(id) = stored.data()
            seen.push(id)
          }
          if !batch.is_empty() {
            ignore(batch_done.try_put(()) catch { _ => false })
          }
        }),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-worker-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(3600),
        ),
        logger=memory,
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is BatchProcessed(events_processed~, ..) &&
            events_processed.to_int() == 0 {
            ignore(empty_pass.try_put(()) catch { _ => false })
          }
        }),
      )
      empty_pass.get()
      append_gc_event(store, "s-1", "e-1", "item-1")
      handle.wake()
      handle.wake()
      batch_done.get()
      assert_eq(seen, ["item-1"])
      handle.stop()
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
        ),
      )
      // Stopping during a 1-hour poll interval did not advance virtual time!
      assert_eq(@runtime.now(), 0L)
      assert_true(
        memory
        .events()
        .any(e => {
          e
          .context()
          .contains(("eventing.service", @json.Json::string("gc-worker-svc")))
        }),
      )
    })
  })
}

///|
test "wasm-gc virtual driver verifies backoff progression and StopHost callback" {
  @driver.run_virtual(() => {
    let failing : GcFailingStore = {
      error: @eventing.EventStoreError::StorageError(reason="offline"),
      calls: Ref(0),
    }
    let checkpoints = @eventing_mem.InMemoryCheckpointStore()
    let stop_host_calls : Ref[Int32] = Ref(0)
    let stopped_signal : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let backoff = @eventing_bridge.BackoffPolicy::new(
      initial_delay=@lander_core.TimeLimit::millis(100),
      max_delay=@lander_core.TimeLimit::millis(500),
      multiplier=2,
    )
    let policy = @eventing_bridge.FailurePolicy::StopAfter(
      max_failures=@eventing_bridge.FailureLimit::parse(3),
      backoff~,
    )
    @eventing_hosting.with_eventing(eventing => {
      let runner = @eventing.CatchUpRunner(
        store=failing,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-backoff"),
        batch_size=@eventing.BatchSize(10),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(_ => ()),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-backoff-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_failure_policy(policy)
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopHost,
          ),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is ProjectionStopped(..) {
            ignore(stopped_signal.try_put(()) catch { _ => false })
          }
        }),
        on_stop_host=() => stop_host_calls.val += 1,
      )
      stopped_signal.get()
      handle.stop()
      assert_eq(failing.calls.val, 3)
      assert_eq(stop_host_calls.val, 1)
      // Attempt 1 waited 100ms, attempt 2 waited 200ms, attempt 3 stopped: virtual clock = 300ms.
      assert_eq(@runtime.now(), 300L)
      assert_eq(@eventing_hosting.runtime_clock().now().epoch_millis(), 300L)
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::Failed(
            @eventing_bridge.EventStoreErrorKind::Storage,
          ),
        ),
      )
    })
  })
}

///|
priv struct ScriptedGcStore {
  inner : @eventing_mem.InMemoryEventStore
  calls : Ref[Int32]
  fail_on : (Int32) -> @eventing.EventStoreError?
}

///|
impl @eventing.EventStore for ScriptedGcStore with fn append(
  self,
  stream_id,
  expected,
  events,
  stream_type~,
) {
  self.inner.append_sync(stream_id, expected, events, stream_type?)
}

///|
impl @eventing.EventStore for ScriptedGcStore with fn read_stream(
  self,
  stream_id,
  options~,
) {
  self.inner.read_stream_sync(stream_id, options~)
}

///|
impl @eventing.EventStore for ScriptedGcStore with fn read_all(self, options~) {
  self.calls.val += 1
  if (self.fail_on)(self.calls.val) is Some(err) {
    raise err
  }
  self.inner.read_all_sync(options~)
}

///|
impl @eventing.EventStore for ScriptedGcStore with fn stream_version(
  self,
  stream_id,
) {
  self.inner.stream_version_sync(stream_id)
}

///|
test "wasm-gc virtual driver ignores wake during backoff and stops immediately at virtual time 0" {
  @driver.run_virtual(() => {
    let failing : GcFailingStore = {
      error: @eventing.EventStoreError::StorageError(reason="offline"),
      calls: Ref(0),
    }
    let checkpoints = @eventing_mem.InMemoryCheckpointStore()
    let entered_backoff : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let policy = @eventing_bridge.FailurePolicy::StopAfter(
      max_failures=@eventing_bridge.FailureLimit::parse(2),
      backoff=@eventing_bridge.BackoffPolicy::fixed(
        @lander_core.TimeLimit::seconds(3600),
      ),
    )
    @eventing_hosting.with_eventing(eventing => {
      let runner = @eventing.CatchUpRunner(
        store=failing,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-backoff-stop"),
        batch_size=@eventing.BatchSize(10),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(_ => ()),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-backoff-stop-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_failure_policy(policy)
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopServiceOnly,
          ),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is BatchFailed(..) {
            ignore(entered_backoff.try_put(()) catch { _ => false })
          }
        }),
      )
      entered_backoff.get()
      // Wake signals during backoff must not trigger an immediate retry or exhaust FailureLimit.
      handle.wake()
      handle.wake()
      @runtime.pause()
      assert_eq(failing.calls.val, 1)
      // Stopping during the 1-hour backoff exits immediately at virtual time 0.
      handle.stop()
      assert_eq(@runtime.now(), 0L)
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
        ),
      )
    })
  })
}

///|
test "wasm-gc virtual driver honors SingleBatch mode and CodecFailurePolicy FollowFailurePolicy" {
  @driver.run_virtual(() => {
    let store = @eventing_mem.InMemoryEventStore(
      clock=@eventing_hosting.runtime_clock(),
    )
    let checkpoints = @eventing_mem.InMemoryCheckpointStore()
    append_gc_event(store, "s-1", "e-1", "one")
    append_gc_event(store, "s-1", "e-2", "two")
    let seen : Array[String] = []
    let pass_done : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
    @eventing_hosting.with_eventing(eventing => {
      let runner = @eventing.CatchUpRunner(
        store~,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-single-batch"),
        batch_size=@eventing.BatchSize(1),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(batch => {
          for stored in batch {
            let Created(v) = stored.data()
            seen.push(v)
          }
        }),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-single-batch-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_catch_up_mode(@eventing_hosting.CatchUpMode::SingleBatch)
          .with_poll_interval(@lander_core.TimeLimit::seconds(3600)),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is BatchProcessed(events_processed~, ..) {
            ignore(
              pass_done.try_put(events_processed.to_int()) catch {
                _ => false
              },
            )
          }
        }),
      )
      assert_eq(pass_done.get(), 1)
      assert_eq(seen, ["one"])
      handle.wake()
      assert_eq(pass_done.get(), 1)
      assert_eq(seen, ["one", "two"])
      handle.stop()
    })
    // CodecFailurePolicy::FollowFailurePolicy retries codec errors according to FailurePolicy.
    let codec_failing : GcFailingStore = {
      error: @eventing.EventStoreError::CodecError(
        @eventing.CodecError::UnknownEventType(
          event_type=@eventing.EventType("Legacy"),
        ),
      ),
      calls: Ref(0),
    }
    let stopped_signal : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let policy = @eventing_bridge.FailurePolicy::StopAfter(
      max_failures=@eventing_bridge.FailureLimit::parse(2),
      backoff=@eventing_bridge.BackoffPolicy::fixed(
        @lander_core.TimeLimit::millis(25),
      ),
    )
    @eventing_hosting.with_eventing(eventing => {
      let runner = @eventing.CatchUpRunner(
        store=codec_failing,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-codec-follow"),
        batch_size=@eventing.BatchSize(10),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(_ => ()),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-codec-follow-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_codec_failure_policy(
            @eventing_hosting.CodecFailurePolicy::FollowFailurePolicy,
          )
          .with_failure_policy(policy)
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopServiceOnly,
          ),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is ProjectionStopped(..) {
            ignore(stopped_signal.try_put(()) catch { _ => false })
          }
        }),
      )
      stopped_signal.get()
      handle.stop()
      assert_eq(codec_failing.calls.val, 2)
      assert_eq(@runtime.now(), 25L)
    })
  })
}

///|
test "wasm-gc virtual driver resets consecutive failures after partial DrainAll progress" {
  @driver.run_virtual(() => {
    let inner = @eventing_mem.InMemoryEventStore(
      clock=@eventing_hosting.runtime_clock(),
    )
    append_gc_event(inner, "s-1", "e-1", "batch-1")
    append_gc_event(inner, "s-1", "e-2", "batch-2")
    let scripted : ScriptedGcStore = {
      inner,
      calls: Ref(0),
      fail_on: call => {
        // Call 1: fails (consecutive failure 1).
        // Call 2: succeeds with batch 1 (DrainAll continues -> resets consecutive failures).
        // Call 3: fails on batch 2 (must be consecutive failure 1, NOT 2!).
        // Call 4: succeeds with batch 2.
        if call == 1 || call == 3 {
          Some(@eventing.EventStoreError::StorageError(reason="transient"))
        } else {
          None
        }
      },
    }
    let checkpoints = @eventing_mem.InMemoryCheckpointStore()
    let seen : Array[String] = []
    let failures : Array[Int32] = []
    let all_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
    let policy = @eventing_bridge.FailurePolicy::StopAfter(
      max_failures=@eventing_bridge.FailureLimit::parse(2),
      backoff=@eventing_bridge.BackoffPolicy::fixed(
        @lander_core.TimeLimit::millis(10),
      ),
    )
    @eventing_hosting.with_eventing(eventing => {
      let runner = @eventing.CatchUpRunner(
        store=scripted,
        checkpoints~,
        projection_name=@eventing.ProjectionName("gc-partial-drain"),
        batch_size=@eventing.BatchSize(1),
        codec=gc_codec(),
        handler=@eventing.ProjectionHandler(batch => {
          for stored in batch {
            let Created(v) = stored.data()
            seen.push(v)
          }
        }),
      )
      let handle = eventing.start_projection(
        @lander_hosting.ServiceName::parse("gc-partial-drain-svc"),
        runner,
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_catch_up_mode(@eventing_hosting.CatchUpMode::DrainAll)
          .with_failure_policy(policy)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
        observer=@eventing_bridge.EventingObserver::new(event => {
          match event {
            BatchFailed(consecutive_failures~, ..) =>
              failures.push(consecutive_failures.to_int())
            BatchProcessed(..) =>
              if seen.length() == 2 {
                ignore(all_done.try_put(()) catch { _ => false })
              }
            _ => ()
          }
        }),
      )
      all_done.get()
      handle.stop()
      assert_eq(seen, ["batch-1", "batch-2"])
      // Both transient failures were consecutive attempt 1 because batch 1 succeeded in between.
      assert_eq(failures, [1, 1])
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
        ),
      )
    })
  })
}
