# Eventing Hosting Bridge

Package: `moonrockz/moon-lander-eventing/hosting`

Integrate `moonrockz/eventing` catch-up projections, reactors, and clocks into
Moon-Lander's `HostBuilder` lifecycle over `moonrockz/moon-lander-runtime`.
The package builds on all four targets (`wasm`, `wasm-gc`, `js`, and `native`).

## Scope and runtime clock

A Moon-Lander host start hook returns when startup completes. Run the host
inside `with_eventing` so background catch-up workers outlive start hooks,
survive external root cancellation until stop hooks finish draining, and exit
cleanly before `with_eventing` returns.

Use `runtime_clock()` to share the active runtime clock across `EventStore` and
`SnapshotConfig` values without panicking on negative readings.

```mbt check
///|
test "configure immutable projection options and runtime clock" {
  let options = @eventing_hosting.ProjectionServiceOptions::default()
    .with_startup_mode(@eventing_hosting.StartupMode::CatchUpBeforeReady)
    .with_terminal_failure_mode(
      @eventing_hosting.TerminalFailureMode::StopServiceOnly,
    )
  assert_eq(
    options.startup_mode(),
    @eventing_hosting.StartupMode::CatchUpBeforeReady,
  )
  assert_true(@eventing_hosting.runtime_clock().now().epoch_millis() >= 0L)
}
```

## Hosted projection service

Register a `CatchUpRunner` with `projection_service`. Use
`ProjectionServiceOptions` to select startup catch-up (`Background` or
`CatchUpBeforeReady`), batch strategy (`SingleBatch` or `DrainAll`), retry
policy (`FailurePolicy` and `CodecFailurePolicy`), and terminal failure action
(`StopHost` or `StopServiceOnly`).

Call `RunningProjection::wake()` to coalesce bursty notifications and trigger
an immediate catch-up pass without waiting for `poll_interval`. When the host
stops, idle or backing-off workers wake immediately while any in-flight batch
finishes and saves its checkpoint.

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "hosted projection service wakes immediately and stops cleanly" {
  let placed_type = @eventing.EventType("order.placed")
  let codec : @eventing.EventCodec[String] = @eventing.EventCodec(
    encode=id => {
      @eventing.EncodedEvent(
        event_type=placed_type,
        payload=@eventing.Payload::Json(@json.Json::string(id)),
      )
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("order.placed", @eventing.Payload::Json(String(id))) => id
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let seen : Array[String] = []
  let caught_up : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let running : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = @lander_hosting.builder(
        @lander_core.AppName::parse("orders"),
        [],
      )
      |> @lander_hosting.with_factory(_ => ())
      |> @lander_hosting.working_dir(@lander_core.AbsolutePath::root())
      |> @lander_hosting.skip_env_source
      |> @lander_hosting.disable_environments
      |> @lander_hosting.disable_standard_flags
      |> @eventing_hosting.projection_service(
        eventing,
        "order-summary",
        _ctx => {
          @eventing.CatchUpRunner(
            store~,
            checkpoints~,
            projection_name=@eventing.ProjectionName("order-summary"),
            batch_size=@eventing.BatchSize(16),
            codec~,
            handler=@eventing.ProjectionHandler(batch => {
              for stored in batch {
                seen.push(stored.data())
              }
            }),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_startup_mode(@eventing_hosting.StartupMode::Background)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
        observer=@eventing_bridge.EventingObserver::new(event => {
          if event is BatchProcessed(events_processed~, ..) &&
            events_processed.to_int() > 0 {
            ignore(caught_up.try_put(()) catch { _ => false })
          }
        }),
        started=handle => running.val = Some(handle),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => {
      let encoded = codec.encode("order-1")
      ignore(
        store.append_sync(
          @eventing.StreamId("order-1"),
          @eventing.ExpectedVersion::Any,
          [encoded.to_proposed_event(event_id=@eventing.EventId("evt-1"))],
        ),
      )
      running.val.unwrap().wake()
      caught_up.get()
      ctx.lifetime.stop_application()
    })
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(seen, ["order-1"])
}
```

## Hosted reactor service

Use `reactor_service` to run an `@eventing.Reactor[E, C]` as a hosted catch-up
service. It propagates each triggering event's `CorrelationId`, sets
`CausationId` from `StoredEvent::event_id`, persists checkpoints, and delegates
lifecycle management to `projection_service`.

```mbt check
///|
#cfg(not(target="wasm-gc"))
async test "hosted reactor service propagates correlation and causation metadata" {
  let placed_type = @eventing.EventType("order.placed")
  let codec : @eventing.EventCodec[String] = @eventing.EventCodec(
    encode=id => {
      @eventing.EncodedEvent(
        event_type=placed_type,
        payload=@eventing.Payload::Json(@json.Json::string(id)),
      )
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("order.placed", @eventing.Payload::Json(String(id))) => id
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let encoded = codec.encode("order-7")
  ignore(
    store.append_sync(
      @eventing.StreamId("order-7"),
      @eventing.ExpectedVersion::Any,
      [
        encoded.to_proposed_event(
          event_id=@eventing.EventId("evt-7"),
          metadata=@eventing.EventMetadata(
            correlation_id=@eventing.CorrelationId("corr-7"),
          ),
        ),
      ],
    ),
  )
  let dispatched : Array[(String, String?, String?)] = []
  let reactor : @eventing.Reactor[String, String] = @eventing.Reactor(react=id => {
    ["ship-" + id]
  })
  let outcome = @eventing_hosting.with_eventing(eventing => {
    let builder = @lander_hosting.builder(
        @lander_core.AppName::parse("fulfillment"),
        [],
      )
      |> @lander_hosting.with_factory(_ => ())
      |> @lander_hosting.working_dir(@lander_core.AbsolutePath::root())
      |> @lander_hosting.skip_env_source
      |> @lander_hosting.disable_environments
      |> @lander_hosting.disable_standard_flags
      |> @eventing_hosting.reactor_service(
        eventing,
        "fulfillment-reactor",
        projection_name=@eventing.ProjectionName("fulfillment-reactor"),
        store~,
        checkpoints~,
        codec~,
        reactor~,
        dispatch=(_ctx, cmd, metadata) => {
          dispatched.push(
            (
              cmd,
              metadata.correlation_id().map(c => c.as_string()),
              metadata.causation_id().map(c => c.as_string()),
            ),
          )
        },
        options=@eventing_hosting.ProjectionServiceOptions::default()
          .with_startup_mode(@eventing_hosting.StartupMode::CatchUpBeforeReady)
          .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
      )
    let host = @lander_hosting.build_ready(builder)
    @lander_hosting.run(host, ctx => ctx.lifetime.stop_application())
  })
  assert_eq(outcome.exit_code(), @lander_hosting.ExitCode::success())
  assert_eq(dispatched, [("ship-order-7", Some("corr-7"), Some("evt-7"))])
}
```
