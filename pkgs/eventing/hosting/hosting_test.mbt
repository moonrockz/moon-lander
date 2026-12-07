///|
priv enum OrderEvent {
  OrderPlaced(String)
  OrderConfirmed(String)
}

///|
priv enum FulfillmentCommand {
  ShipOrder(String)
}

///|
priv suberror FactoryFailure {
  MissingDependency(String)
}

///|
fn order_codec() -> @eventing.EventCodec[OrderEvent] {
  let placed_type = @eventing.EventType("OrderPlaced") catch { _ => panic() }
  let confirmed_type = @eventing.EventType("OrderConfirmed") catch {
    _ => panic()
  }
  @eventing.EventCodec(
    encode=event => {
      match event {
        OrderPlaced(id) =>
          @eventing.EncodedEvent(
            event_type=placed_type,
            payload=@eventing.Payload::Json(@json.Json::string(id)),
          )
        OrderConfirmed(id) =>
          @eventing.EncodedEvent(
            event_type=confirmed_type,
            payload=@eventing.Payload::Json(@json.Json::string(id)),
          )
      }
    },
    decode=(event_type, payload) => {
      let id = match payload {
        @eventing.Payload::Json(@json.Json::String(text)) => text
        _ =>
          raise @eventing.CodecError::MalformedPayload(
            event_type~,
            reason="expected string payload",
          )
      }
      match event_type.as_string() {
        "OrderPlaced" => OrderPlaced(id)
        "OrderConfirmed" => OrderConfirmed(id)
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
fn append_order_event(
  store : @eventing_mem.InMemoryEventStore,
  stream : String,
  event_id : String,
  event : OrderEvent,
  correlation? : String,
) -> Unit raise {
  let metadata = match correlation {
    Some(corr) =>
      @eventing.EventMetadata(correlation_id=@eventing.CorrelationId(corr))
    None => @eventing.EventMetadata::empty()
  }
  let encoded = order_codec().encode(event)
  ignore(
    store.append_sync(
      @eventing.StreamId(stream),
      @eventing.ExpectedVersion::Any,
      [
        encoded.to_proposed_event(
          event_id=@eventing.EventId(event_id),
          metadata~,
        ),
      ],
    ),
  )
}

///|
fn test_builder() -> @lander_hosting.HostBuilder[Unit] raise {
  @lander_hosting.builder(@lander_core.AppName::parse("order-app"), [])
  |> @lander_hosting.with_factory(_ => ())
  |> @lander_hosting.working_dir(@lander_core.AbsolutePath::root())
  |> @lander_hosting.skip_env_source
  |> @lander_hosting.disable_environments
  |> @lander_hosting.disable_standard_flags
}

///|
priv struct FailingEventStore {
  error : @eventing.EventStoreError
  calls : Ref[Int32]
}

///|
impl @eventing.EventStore for FailingEventStore with fn append(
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
impl @eventing.EventStore for FailingEventStore with fn read_stream(
  self,
  _stream_id,
  options~,
) {
  ignore(options)
  self.calls.val += 1
  raise self.error
}

///|
impl @eventing.EventStore for FailingEventStore with fn read_all(self, options~) {
  ignore(options)
  self.calls.val += 1
  raise self.error
}

///|
impl @eventing.EventStore for FailingEventStore with fn stream_version(
  self,
  _stream_id,
) {
  self.calls.val += 1
  raise self.error
}

///|
async test "with_eventing protects workers from root cancellation until body exits" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  append_order_event(store, "order-1", "evt-1", OrderPlaced("order-1"))
  let batch_started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let release_batch : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let drained : Ref[Bool] = Ref(false)
  let outer_started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @aio.with_task_group(root => {
    let worker_owner = root.spawn(allow_failure=true, () => {
      @eventing_hosting.with_eventing(eventing => {
        let runner = @eventing.CatchUpRunner(
          store~,
          checkpoints~,
          projection_name=@eventing.ProjectionName("cancel-drain"),
          batch_size=@eventing.BatchSize(10),
          codec=order_codec(),
          handler=@eventing.ProjectionHandler(_batch => {
            ignore(batch_started.try_put(()) catch { _ => false })
            release_batch.get() catch {
              err =>
                raise @eventing.EventStoreError::StorageError(reason="\{err}")
            }
          }),
        )
        let handle = eventing.start_projection(
          @lander_hosting.ServiceName::parse("cancel-drain-svc"),
          runner,
          options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
            @lander_core.TimeLimit::seconds(60),
          ),
        )
        batch_started.get()
        outer_started.put(())
        // Wait for cancellation from root, then drain inside protect_from_cancel
        // just like a host stop hook does during signal-driven cancellation.
        let _ = @runtime.handle_cancellation(() => {
          let never : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
          never.get()
        })
        @runtime.protect_from_cancel(() => {
          release_batch.put(())
          handle.stop()
          drained.val = checkpoints.load_sync(
              @eventing.ProjectionName("cancel-drain"),
            )
            is Some(_)
        })
      })
    })
    outer_started.get()
    worker_owner.cancel()
    worker_owner.wait() catch {
      _ => ()
    }
  })
  assert_true(drained.val)
}

///|
async test "with_eventing cancels unstopped workers before returning" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let observed : Array[@eventing_bridge.EventingTelemetryEvent] = []
  let handle_ref : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let first_pass : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @eventing_hosting.with_eventing(eventing => {
    let runner = @eventing.CatchUpRunner(
      store~,
      checkpoints~,
      projection_name=@eventing.ProjectionName("unstopped-proj"),
      batch_size=@eventing.BatchSize(10),
      codec=order_codec(),
      handler=@eventing.ProjectionHandler(_batch => ()),
    )
    let observer = @eventing_bridge.EventingObserver::new(event => {
      observed.push(event)
      if event is BatchProcessed(..) {
        ignore(first_pass.try_put(()) catch { _ => false })
      }
    })
    let handle = eventing.start_projection(
      @lander_hosting.ServiceName::parse("unstopped-svc"),
      runner,
      options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
        @lander_core.TimeLimit::seconds(60),
      ),
      observer~,
    )
    handle_ref.val = Some(handle)
    first_pass.get()
  })
  let handle = handle_ref.val.unwrap()
  assert_eq(
    handle.status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::Cancelled,
    ),
  )
  assert_true(
    observed.any(event => {
      event
      is ProjectionStopped(
        reason=@eventing_bridge.ProjectionStopReason::Cancelled,
        ..
      )
    }),
  )
}

///|
async test "projection_service Background mode, coalesced wake, and immediate stop during long poll" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let processed : Array[String] = []
  let idle_pass : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let got_event : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let running_ref : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let memory = @logging.MemoryLogger::new()
  let observer = @eventing_bridge.EventingObserver::new(event => {
    match event {
      BatchProcessed(events_processed~, ..) =>
        if events_processed.to_int() == 0 {
          ignore(idle_pass.try_put(()) catch { _ => false })
        } else if events_processed.to_int() >= 2 {
          ignore(got_event.try_put(()) catch { _ => false })
        }
      _ => ()
    }
  })
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "order-summary",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("order-summary"),
            batch_size=@eventing.BatchSize(10),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(batch => {
              for stored in batch {
                match stored.data() {
                  OrderPlaced(id) | OrderConfirmed(id) => processed.push(id)
                }
              }
            }),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_startup_mode(@eventing_hosting.StartupMode::Background)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
        logger=memory,
        observer~,
        started=handle => running_ref.val = Some(handle),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      let handle = running_ref.val.unwrap()
      assert_eq(handle.service_name().to_string(), "order-summary")
      assert_eq(handle.projection_name().as_string(), "order-summary")
      // Wait for initial empty background pass to enter 60s poll wait.
      idle_pass.get()
      append_order_event(store, "order-1", "evt-1", OrderPlaced("order-1"))
      append_order_event(store, "order-2", "evt-2", OrderPlaced("order-2"))
      // Repeated wake calls coalesce without blocking and wake immediately.
      handle.wake()
      handle.wake()
      handle.wake()
      got_event.get()
      assert_eq(processed, ["order-1", "order-2"])
      assert_eq(handle.status().total_events_processed().to_int(), 2)
      // Request stop while worker is idle on a 60s poll interval: must exit immediately.
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(outcome.failures().length(), 0)
  let handle = running_ref.val.unwrap()
  assert_eq(
    handle.status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
  assert_true(
    memory
    .events()
    .any(e => {
      e
      .context()
      .contains(("eventing.service", @json.Json::string("order-summary"))) &&
      e
      .context()
      .contains(("eventing.projection", @json.Json::string("order-summary")))
    }),
  )
}

///|
async test "projection_service CatchUpBeforeReady completes initial pass before started" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  append_order_event(store, "order-1", "evt-1", OrderPlaced("order-1"))
  append_order_event(store, "order-2", "evt-2", OrderConfirmed("order-2"))
  let processed : Array[String] = []
  let seen_at_started : Ref[Int32] = Ref(0)
  let status_total_at_started : Ref[Int32] = Ref(0)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "ready-summary",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("ready-summary"),
            batch_size=@eventing.BatchSize(1),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(batch => {
              for stored in batch {
                match stored.data() {
                  OrderPlaced(id) | OrderConfirmed(id) => processed.push(id)
                }
              }
            }),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_startup_mode(@eventing_hosting.StartupMode::CatchUpBeforeReady)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
        started=handle => {
          seen_at_started.val = processed.length()
          status_total_at_started.val = handle
            .status()
            .total_events_processed()
            .to_int()
        },
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => ctx.lifetime.stop_application())
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(seen_at_started.val, 2)
  assert_eq(status_total_at_started.val, 2)
  assert_eq(processed, ["order-1", "order-2"])
}

///|
async test "projection_service raises BuildFailed when factory fails" {
  let started_called : Ref[Bool] = Ref(false)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let build : async (@lander_hosting.Context[Unit]) -> @eventing.CatchUpRunner[
      OrderEvent,
    ] = _ctx => {
      raise FactoryFailure::MissingDependency("secret-dsn=postgres://x")
    }
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "broken-builder",
        build,
        started=_ => started_called.val = true,
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => ctx.lifetime.stop_application())
  })
  assert_false(started_called.val)
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::failure())
  match outcome.stop_reason() {
    StartFailed(
      @eventing_hosting.ProjectionServiceError::BuildFailed(service~, cause~),
    ) => {
      assert_eq(service.to_string(), "broken-builder")
      assert_true(cause is FactoryFailure::MissingDependency(_))
    }
    _ => fail("expected StartFailed(BuildFailed)")
  }
}

///|
async test "projection_service raises StartupFailed when CatchUpBeforeReady fails" {
  let secret = "secret-password-in-reason"
  let failing_store : FailingEventStore = {
    error: @eventing.EventStoreError::StorageError(reason=secret),
    calls: Ref(0),
  }
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let started_called : Ref[Bool] = Ref(false)
  let memory = @logging.MemoryLogger::new()
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "startup-fail-svc",
        _ctx => {
          @eventing.CatchUpRunner(
            store=failing_store,
            checkpoints~,
            projection_name=@eventing.ProjectionName("startup-fail-proj"),
            batch_size=@eventing.BatchSize(10),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(_ => ()),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default().with_startup_mode(
          @eventing_hosting.StartupMode::CatchUpBeforeReady,
        ),
        logger=memory,
        started=_ => started_called.val = true,
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => ctx.lifetime.stop_application())
  })
  assert_false(started_called.val)
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::failure())
  match outcome.stop_reason() {
    StartFailed(
      @eventing_hosting.ProjectionServiceError::StartupFailed(
        service~,
        projection~,
        error~,
      ),
    ) => {
      assert_eq(service.to_string(), "startup-fail-svc")
      assert_eq(projection.as_string(), "startup-fail-proj")
      assert_eq(
        @eventing_bridge.classify_store_error(error),
        @eventing_bridge.EventStoreErrorKind::Storage,
      )
    }
    _ => fail("expected StartFailed(StartupFailed)")
  }
  assert_true(memory.events().any(e => e.level == @logging.Level::Error))
  for entry in memory.events() {
    assert_false(entry.to_line().contains(secret))
  }
}

///|
async test "projection_service drains in-flight batch and saves checkpoint on stop without starting next batch" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  append_order_event(store, "order-1", "evt-1", OrderPlaced("order-1"))
  append_order_event(store, "order-2", "evt-2", OrderPlaced("order-2"))
  let batch_entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let allow_finish : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let batches_handled : Ref[Int32] = Ref(0)
  let running_ref : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "drain-svc",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("drain-proj"),
            batch_size=@eventing.BatchSize(1),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(_batch => {
              batches_handled.val += 1
              ignore(batch_entered.try_put(()) catch { _ => false })
              allow_finish.get() catch {
                err =>
                  raise @eventing.EventStoreError::StorageError(reason="\{err}")
              }
            }),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_catch_up_mode(@eventing_hosting.CatchUpMode::DrainAll)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
        started=handle => running_ref.val = Some(handle),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      batch_entered.get()
      // Release the in-flight batch once the host enters stopping phase.
      ctx.lifetime.on_stopping(() => {
        ignore(allow_finish.try_put(()) catch { _ => false })
      })
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  // Only the in-flight first batch ran; the second batch was not started after stop.
  assert_eq(batches_handled.val, 1)
  assert_eq(
    checkpoints.load_sync(@eventing.ProjectionName("drain-proj")),
    Some(@eventing.GlobalPosition::first()),
  )
  assert_eq(
    running_ref.val.unwrap().status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
}

///|
async test "projection_service StopHost stops host with failure exit code on terminal failure" {
  let secret = "secret-db-token-777"
  let failing_store : FailingEventStore = {
    error: @eventing.EventStoreError::StorageError(reason=secret),
    calls: Ref(0),
  }
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let memory = @logging.MemoryLogger::new()
  let stopped_events : Array[@eventing_bridge.ProjectionStopReason] = []
  let observer = @eventing_bridge.EventingObserver::new(event => {
    if event is ProjectionStopped(reason~, ..) {
      stopped_events.push(reason)
    }
  })
  let policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(2),
    backoff=@eventing_bridge.BackoffPolicy::fixed(
      @lander_core.TimeLimit::millis(1),
    ),
  )
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "stop-host-svc",
        _ctx => {
          @eventing.CatchUpRunner(
            store=failing_store,
            checkpoints~,
            projection_name=@eventing.ProjectionName("stop-host-proj"),
            batch_size=@eventing.BatchSize(10),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(_ => ()),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_failure_policy(policy)
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopHost,
          ),
        logger=memory,
        observer~,
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      // Wait until the worker requests host stop.
      let done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
      ctx.lifetime.on_stopping(() => {
        ignore(done.try_put(()) catch { _ => false })
      })
      if !ctx.stop_requested() {
        done.get()
      }
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::failure())
  assert_eq(failing_store.calls.val, 2)
  assert_eq(stopped_events, [
    @eventing_bridge.ProjectionStopReason::Failed(
      @eventing_bridge.EventStoreErrorKind::Storage,
    ),
  ])
  assert_true(
    outcome
    .failures()
    .any(err => {
      err
      is @eventing_hosting.ProjectionServiceError::WorkerFailed(
        service~,
        projection~,
        ..
      ) &&
      service.to_string() == "stop-host-svc" &&
      projection.as_string() == "stop-host-proj"
    }),
  )
  assert_true(memory.events().any(e => e.level == @logging.Level::Error))
  for entry in memory.events() {
    assert_false(entry.to_line().contains(secret))
  }
}

///|
async test "projection_service StopServiceOnly isolates terminal failure without stopping host" {
  let failing_store : FailingEventStore = {
    error: @eventing.EventStoreError::CodecError(
      @eventing.CodecError::UnknownEventType(
        event_type=@eventing.EventType("LegacyV0"),
      ),
    ),
    calls: Ref(0),
  }
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let worker_stopped : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let running_ref : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let observer = @eventing_bridge.EventingObserver::new(event => {
    if event is ProjectionStopped(..) {
      ignore(worker_stopped.try_put(()) catch { _ => false })
    }
  })
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.projection_service(
        eventing,
        "isolated-svc",
        _ctx => {
          @eventing.CatchUpRunner(
            store=failing_store,
            checkpoints~,
            projection_name=@eventing.ProjectionName("isolated-proj"),
            batch_size=@eventing.BatchSize(10),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(_ => ()),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_codec_failure_policy(
            @eventing_hosting.CodecFailurePolicy::StopImmediately,
          )
          .with_terminal_failure_mode(
            @eventing_hosting.TerminalFailureMode::StopServiceOnly,
          ),
        observer~,
        started=handle => running_ref.val = Some(handle),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      worker_stopped.get()
      // Host must still be running after worker stopped.
      assert_false(ctx.stop_requested())
      let handle = running_ref.val.unwrap()
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::Failed(
            @eventing_bridge.EventStoreErrorKind::Codec,
          ),
        ),
      )
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(outcome.failures().length(), 0)
  // CodecFailurePolicy::StopImmediately stops on the very first failure.
  assert_eq(failing_store.calls.val, 1)
}

///|
async test "reactor_service dispatches commands with causal metadata and persists checkpoints" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  append_order_event(
    store,
    "order-1",
    "evt-placed-1",
    OrderPlaced("order-1"),
    correlation="corr-order-1",
  )
  append_order_event(
    store,
    "order-1",
    "evt-confirmed-1",
    OrderConfirmed("order-1"),
    correlation="corr-order-1",
  )
  let reactor : @eventing.Reactor[OrderEvent, FulfillmentCommand] = @eventing.Reactor(react=event => {
      match event {
        OrderPlaced(id) => [FulfillmentCommand::ShipOrder(id)]
        OrderConfirmed(_) => []
      }
    },
  )
  let dispatched : Array[(String, String?, String?)] = []
  let done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @eventing_hosting.reactor_service(
        eventing,
        "fulfillment-reactor",
        projection_name=@eventing.ProjectionName("fulfillment-reactor"),
        store~,
        checkpoints~,
        codec=order_codec(),
        reactor~,
        dispatch=(_ctx, cmd, metadata) => {
          let ShipOrder(id) = cmd
          dispatched.push(
            (
              id,
              metadata.correlation_id().map(c => c.as_string()),
              metadata.causation_id().map(c => c.as_string()),
            ),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(60),
        ),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is BatchProcessed(events_processed~, ..) &&
            events_processed.to_int() >= 2 {
            ignore(done.try_put(()) catch { _ => false })
          }
        }),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      done.get()
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(dispatched, [
    ("order-1", Some("corr-order-1"), Some("evt-placed-1")),
  ])
  assert_true(
    checkpoints.load_sync(@eventing.ProjectionName("fulfillment-reactor"))
    is Some(_),
  )
}

///|
async test "projection_service cancels stuck batch handler when host shutdown timeout expires" {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  append_order_event(store, "order-1", "evt-1", OrderPlaced("order-1"))
  let batch_entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let stuck : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let running_ref : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = test_builder()
      |> @lander_hosting.shutdown_timeout(@lander_core.TimeLimit::millis(20))
      |> @eventing_hosting.projection_service(
        eventing,
        "stuck-svc",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("stuck-proj"),
            batch_size=@eventing.BatchSize(1),
            codec=order_codec(),
            handler=@eventing.ProjectionHandler(_batch => {
              ignore(batch_entered.try_put(()) catch { _ => false })
              stuck.get() catch {
                err =>
                  raise @eventing.EventStoreError::StorageError(reason="\{err}")
              }
            }),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(60),
        ),
        started=handle => running_ref.val = Some(handle),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      batch_entered.get()
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::failure())
  assert_eq(
    running_ref.val.unwrap().status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::Cancelled,
    ),
  )
}
