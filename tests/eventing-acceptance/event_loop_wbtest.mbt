///|
test "sync mediator decider step pipeline runs on wasm, js, and native" {
  scenario_sync_mediator_pipeline()
}

///|
async test "cross-package mediator, actors, and EventingScope projection run end-to-end" {
  scenario_mediator_actor_and_hosted_projection()
}

///|
async test "EntityManager two-stream lifecycle, idle retirement, and reopen run end-to-end" {
  scenario_entity_manager_lifecycle()
}

///|
async test "Maintenance and archive jobs enforce budgets, holds, and clean shutdown end-to-end" {
  scenario_maintenance_and_archive_jobs()
}

///|
async test "full HostBuilder run with projection_service, reactor_service, mediator, and DeciderActor" {
  let clock = @eventing_hosting.runtime_clock()
  let order_store = @eventing_mem.InMemoryEventStore(clock~)
  let fulfillment_store = @eventing_mem.InMemoryEventStore(clock~)
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let memory = @logging.MemoryLogger::new()
  let observer = @eventing_bridge.EventingObserver::from_logger(memory)
  let summary_seen : Array[(String, Int32)] = []
  let summary_ready : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let reactor_ready : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let summary_handle : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let reactor_handle : Ref[@eventing_hosting.RunningProjection?] = Ref(None)
  let shipped_causal : Ref[(String?, String?)] = Ref((None, None))
  let outcome = @eventing_hosting.with_eventing(eventing => {
    @actors_rt.scope(actor_scope => {
      let fulfillment_actor = @eventing_actors.DeciderActor::spawn(
        actor_scope,
        stream_id=@eventing.StreamId("shipment-order-99"),
        store=fulfillment_store,
        decider=fulfillment_decider(),
        codec=fulfillment_codec(),
        id_generator=sequential_ids("host-ship"),
        observer~,
      )
      let builder = @hosting.builder(@lander_core.AppName::parse("acme-host"), [])
        |> @hosting.with_factory(_ => ())
        |> @hosting.working_dir(@lander_core.AbsolutePath::root())
        |> @hosting.skip_env_source
        |> @hosting.disable_environments
        |> @hosting.disable_standard_flags
        |> @eventing_hosting.projection_service(
          eventing,
          "order-summary",
          _ctx => {
            @eventing.CatchUpRunner(
              store=order_store,
              checkpoints~,
              projection_name=@eventing.ProjectionName("host-order-summary"),
              batch_size=@eventing.BatchSize(16),
              codec=order_codec(),
              handler=@eventing.ProjectionHandler(batch => {
                for stored in batch {
                  if stored.data() is OrderPlaced(qty) {
                    summary_seen.push((stored.stream_id().as_string(), qty))
                  }
                }
              }),
            )
          },
          options=@eventing_hosting.ProjectionServiceOptions::default()
            .with_startup_mode(
              @eventing_hosting.StartupMode::CatchUpBeforeReady,
            )
            .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
          logger=memory,
          observer=observer.combine(
            @eventing_bridge.EventingObserver::new(event => {
              if event is BatchProcessed(events_processed~, ..) &&
                events_processed.to_int() > 0 {
                ignore(summary_ready.try_put(()) catch { _ => false })
              }
            }),
          ),
          started=handle => summary_handle.val = Some(handle),
        )
        |> @eventing_hosting.reactor_service(
          eventing,
          "fulfillment-reactor",
          projection_name=@eventing.ProjectionName("host-fulfillment-reactor"),
          store=order_store,
          checkpoints~,
          codec=order_codec(),
          reactor=fulfillment_reactor(),
          dispatch=(_ctx, cmd, metadata) => {
            shipped_causal.val = (
              metadata.correlation_id().map(c => c.as_string()),
              metadata.causation_id().map(c => c.as_string()),
            )
            let _ = fulfillment_actor.execute(cmd, metadata~) catch {
              err =>
                raise @eventing.EventStoreError::StorageError(reason="\{err}")
            }
          },
          options=@eventing_hosting.ProjectionServiceOptions::default()
            .with_startup_mode(
              @eventing_hosting.StartupMode::CatchUpBeforeReady,
            )
            .with_poll_interval(@lander_core.TimeLimit::seconds(60)),
          logger=memory,
          observer=observer.combine(
            @eventing_bridge.EventingObserver::new(event => {
              if event is BatchProcessed(events_processed~, ..) &&
                events_processed.to_int() > 0 {
                ignore(reactor_ready.try_put(()) catch { _ => false })
              }
            }),
          ),
          started=handle => reactor_handle.val = Some(handle),
        )
      let host = @hosting.build_ready(builder)
      @hosting.run(host, ctx => {
        let order_runner = @eventing.DeciderRunner(
          store=order_store,
          decider=order_decider(),
          codec=order_codec(),
          id_generator=sequential_ids("host-ord"),
        )
        let sender = @eventing_mediator.decider_sender(order_runner, observer~)
        let res = sender.send(
          (),
          @eventing_mediator.StreamCommand::new(
            stream_id=@eventing.StreamId("order-99"),
            command=OrderCommand::PlaceOrder(7),
            metadata=@eventing.EventMetadata(
              correlation_id=@eventing.CorrelationId("corr-99"),
            ),
          ),
        )
        guard res is Accepted(events~, ..) else { fail("expected Accepted") }
        let event_id = events[0].event_id().as_string()
        summary_handle.val.unwrap().wake()
        reactor_handle.val.unwrap().wake()
        summary_ready.get()
        reactor_ready.get()
        assert_eq(summary_seen, [("order-99", 7)])
        assert_eq(fulfillment_actor.state(), FulfillmentState::Scheduled(7))
        assert_eq(shipped_causal.val, (Some("corr-99"), Some(event_id)))
        ctx.lifetime.stop_application()
      })
    })
  })
  assert_eq(outcome.exit_code(), @hosting.ExitCode::success())
  assert_eq(outcome.failures().length(), 0)
  assert_eq(
    summary_handle.val.unwrap().status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
  assert_eq(
    reactor_handle.val.unwrap().status().state(),
    @eventing_hosting.ProjectionServiceState::Stopped(
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
}
