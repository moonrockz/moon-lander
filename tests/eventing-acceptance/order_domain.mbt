///|
/// Shared Order and Fulfillment domain for cross-package acceptance scenarios
/// covering `mediator`, `actors`, and `hosting` eventing bridges.
pub(all) enum OrderCommand {
  PlaceOrder(Int32)
  ConfirmOrder
}

///|
#derive(Eq, Debug)
pub(all) enum OrderEvent {
  OrderPlaced(Int32)
  OrderConfirmed
}

///|
#derive(Eq, Debug)
pub(all) enum OrderState {
  NotPlaced
  Placed(Int32)
  Confirmed(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum OrderRejection {
  AlreadyPlaced
  NotYetPlaced
  AlreadyConfirmed
}

///|
pub(all) enum FulfillmentCommand {
  ScheduleShipment(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum FulfillmentEvent {
  ShipmentScheduled(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum FulfillmentState {
  Unscheduled
  Scheduled(Int32)
}

///|
#derive(Eq, Debug)
pub(all) enum FulfillmentRejection {
  AlreadyScheduled
}

///|
pub fn order_decider() -> @eventing.Decider[
  OrderCommand,
  OrderState,
  OrderEvent,
  OrderRejection,
] {
  @eventing.Decider(
    initial=OrderState::NotPlaced,
    decide=(command, state) => {
      match (command, state) {
        (PlaceOrder(qty), NotPlaced) => Ok([OrderPlaced(qty)])
        (PlaceOrder(_), _) => Err(AlreadyPlaced)
        (ConfirmOrder, Placed(_)) => Ok([OrderConfirmed])
        (ConfirmOrder, NotPlaced) => Err(NotYetPlaced)
        (ConfirmOrder, Confirmed(_)) => Err(AlreadyConfirmed)
      }
    },
    evolve=(state, event) => {
      match (state, event) {
        (_, OrderPlaced(qty)) => Placed(qty)
        (Placed(qty), OrderConfirmed) => Confirmed(qty)
        (other, _) => other
      }
    },
    is_terminal=state => state is Confirmed(_),
  )
}

///|
pub fn fulfillment_decider() -> @eventing.Decider[
  FulfillmentCommand,
  FulfillmentState,
  FulfillmentEvent,
  FulfillmentRejection,
] {
  @eventing.Decider(
    initial=FulfillmentState::Unscheduled,
    decide=(command, state) => {
      match (command, state) {
        (ScheduleShipment(qty), Unscheduled) => Ok([ShipmentScheduled(qty)])
        (ScheduleShipment(_), Scheduled(_)) => Err(AlreadyScheduled)
      }
    },
    evolve=(state, event) => {
      match (state, event) {
        (_, ShipmentScheduled(qty)) => Scheduled(qty)
      }
    },
    is_terminal=state => state is Scheduled(_),
  )
}

///|
pub fn order_codec() -> @eventing.EventCodec[OrderEvent] {
  let placed_type = @eventing.EventType("order.placed") catch { _ => panic() }
  let confirmed_type = @eventing.EventType("order.confirmed") catch {
    _ => panic()
  }
  @eventing.EventCodec(
    encode=event => {
      match event {
        OrderPlaced(qty) =>
          @eventing.EncodedEvent(
            event_type=placed_type,
            payload=@eventing.Payload::Json(@json.Json::number(qty.to_double())),
          )
        OrderConfirmed =>
          @eventing.EncodedEvent(
            event_type=confirmed_type,
            payload=@eventing.Payload::Json(@json.Json::null()),
          )
      }
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("order.placed", @eventing.Payload::Json(Number(n, ..))) =>
          OrderPlaced(n.to_int())
        ("order.confirmed", _) => OrderConfirmed
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
pub fn fulfillment_codec() -> @eventing.EventCodec[FulfillmentEvent] {
  let scheduled_type = @eventing.EventType("fulfillment.scheduled") catch {
    _ => panic()
  }
  @eventing.EventCodec(
    encode=event => {
      let ShipmentScheduled(qty) = event
      @eventing.EncodedEvent(
        event_type=scheduled_type,
        payload=@eventing.Payload::Json(@json.Json::number(qty.to_double())),
      )
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("fulfillment.scheduled", @eventing.Payload::Json(Number(n, ..))) =>
          ShipmentScheduled(n.to_int())
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
}

///|
pub fn fulfillment_reactor() -> @eventing.Reactor[
  OrderEvent,
  FulfillmentCommand,
] {
  @eventing.Reactor(react=event => {
    match event {
      OrderPlaced(qty) => [ScheduleShipment(qty)]
      OrderConfirmed => []
    }
  })
}

///|
pub fn sequential_ids(prefix : String) -> @eventing.IdGenerator {
  let counter : Ref[Int32] = Ref(0)
  @eventing.IdGenerator(() => {
    counter.val += 1
    @eventing.EventId("\{prefix}-\{counter.val}") catch {
      _ => panic()
    }
  })
}

///|
/// End-to-end scenario across mediator + actors + hosting bridges that runs on
/// all four targets (core async event loop on wasm/js/native and virtual-time
/// driver on wasm-gc).
pub async fn scenario_mediator_actor_and_hosted_projection() -> Unit {
  let clock = @eventing_hosting.runtime_clock()
  let order_store = @eventing_mem.InMemoryEventStore(clock~)
  let fulfillment_store = @eventing_mem.InMemoryEventStore(clock~)
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let memory_logger = @logging.MemoryLogger::new()
  let observer = @eventing_bridge.EventingObserver::from_logger(memory_logger)
  let summary_totals : Array[(String, Int32)] = []
  let projection_idle : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let projection_caught_up : @runtime.Queue[Unit] = @runtime.Queue(
    kind=Unbounded,
  )
  let shipment_causation : Ref[String?] = Ref(None)
  let shipment_correlation : Ref[String?] = Ref(None)
  @eventing_hosting.with_eventing(eventing => {
    // Verify projection_service and reactor_service compile on every target
    // (including wasm-gc).
    let sample_builder : @hosting.HostBuilder[Unit] = @hosting.builder(
      @lander_core.AppName::parse("acme-orders"),
      [],
    )
    let _ = @eventing_hosting.projection_service(
      sample_builder,
      eventing,
      "order-summary-compile-check",
      _ctx => {
        @eventing.CatchUpRunner(
          store=order_store,
          checkpoints~,
          projection_name=@eventing.ProjectionName("order-summary-check"),
          batch_size=@eventing.BatchSize(16),
          codec=order_codec(),
          handler=@eventing.ProjectionHandler(_ => ()),
        )
      },
    )
    @actors_rt.scope(actor_scope => {
      // 1. Spawn a warm single-writer DeciderActor for Fulfillment.
      let fulfillment_actor = @eventing_actors.DeciderActor::spawn(
        actor_scope,
        stream_id=@eventing.StreamId("shipment-order-42"),
        store=fulfillment_store,
        decider=fulfillment_decider(),
        codec=fulfillment_codec(),
        id_generator=sequential_ids("ship-evt"),
        observer~,
      )
      // 2. Wire a mediator Sender backed by the warm DeciderActor for reactor commands.
      let fulfillment_sender : @mediator_async.Sender[
        Unit,
        @eventing_mediator.StreamCommand[FulfillmentCommand],
        @eventing.CommandOutcome[
          FulfillmentState,
          FulfillmentEvent,
          FulfillmentRejection,
        ],
      ] = @mediator_async.sender((_ctx, stream_cmd) => {
        shipment_correlation.val = stream_cmd
          .metadata()
          .correlation_id()
          .map(c => c.as_string())
        shipment_causation.val = stream_cmd
          .metadata()
          .causation_id()
          .map(c => c.as_string())
        fulfillment_actor.execute(
          stream_cmd.command(),
          metadata=stream_cmd.metadata(),
        )
      })
      // 3. Subscribe reactor_topic_handler on a mediator Topic for Order events.
      let order_topic : @mediator_async.Topic[
        Unit,
        @eventing.StoredEvent[OrderEvent],
      ] = @mediator_async.topic(
        @eventing_mediator.reactor_topic_handler(
          fulfillment_reactor(),
          route=_ => {
            @eventing.StreamId("shipment-order-42") catch {
              _ => panic()
            }
          },
          sender=fulfillment_sender,
        ),
      )
      // 4. Build a mediator decider_sender for Order commands with post-commit publish.
      let order_runner = @eventing.DeciderRunner(
        store=order_store,
        decider=order_decider(),
        codec=order_codec(),
        id_generator=sequential_ids("ord-evt"),
        stream_type=@eventing.StreamType("order"),
      )
      let order_sender = @eventing_mediator.decider_sender(
        order_runner,
        publish=@eventing_mediator.EventPublisher::per_event(order_topic),
        observer~,
      )
      // 5. Start a hosted catch-up projection worker inside EventingScope.
      let summary_runner = @eventing.CatchUpRunner(
        store=order_store,
        checkpoints~,
        projection_name=@eventing.ProjectionName("order-summary"),
        batch_size=@eventing.BatchSize(16),
        codec=order_codec(),
        handler=@eventing.ProjectionHandler(batch => {
          for stored in batch {
            match stored.data() {
              OrderPlaced(qty) =>
                summary_totals.push((stored.stream_id().as_string(), qty))
              OrderConfirmed => ()
            }
          }
        }),
      )
      let projection_observer = observer.combine(
        @eventing_bridge.EventingObserver::new(event => {
          match event {
            BatchProcessed(events_processed~, ..) =>
              if events_processed.to_int() == 0 {
                ignore(projection_idle.try_put(()) catch { _ => false })
              } else {
                ignore(projection_caught_up.try_put(()) catch { _ => false })
              }
            _ => ()
          }
        }),
      )
      let handle = eventing.start_projection(
        @hosting.ServiceName::parse("order-summary"),
        summary_runner,
        options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
          @lander_core.TimeLimit::seconds(60),
        ),
        logger=memory_logger,
        observer=projection_observer,
      )
      projection_idle.get()
      // 6. Send PlaceOrder through mediator with secret custom metadata that must not leak.
      let secret = "bearer-secret-xyz"
      let command = @eventing_mediator.StreamCommand::new(
        stream_id=@eventing.StreamId("order-42"),
        command=OrderCommand::PlaceOrder(5),
        metadata=@eventing.EventMetadata(
          correlation_id=@eventing.CorrelationId("corr-order-42"),
          custom={ "auth_token": secret },
        ),
      )
      let outcome = order_sender.send((), command)
      guard outcome is Accepted(state=Placed(5), events~) else {
        fail("expected OrderPlaced accepted")
      }
      assert_eq(events.length(), 1)
      let placed_event_id = events[0].event_id().as_string()
      // 7. Verify reactor dispatched to the warm DeciderActor with causal lineage.
      assert_eq(fulfillment_actor.state(), FulfillmentState::Scheduled(5))
      assert_eq(shipment_correlation.val, Some("corr-order-42"))
      assert_eq(shipment_causation.val, Some(placed_event_id))
      // 8. Wake the hosted projection and verify read model + checkpoint + graceful stop.
      handle.wake()
      projection_caught_up.get()
      assert_eq(summary_totals, [("order-42", 5)])
      assert_true(
        checkpoints.load_sync(@eventing.ProjectionName("order-summary"))
        is Some(_),
      )
      handle.stop()
      assert_eq(
        handle.status().state(),
        @eventing_hosting.ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
        ),
      )
      // Verify structured logs omit custom secret values.
      assert_true(memory_logger.events().length() > 0)
      for entry in memory_logger.events() {
        assert_false(entry.to_line().contains(secret))
      }
    })
  })
}

///|
/// Pure synchronous scenario exercising `decider_step_sender`,
/// `reject_on_domain_rejection_sync`, and `publish_events_sync` on all targets.
pub fn scenario_sync_mediator_pipeline() -> Unit raise {
  let step_sender = @eventing_mediator.decider_step_sender(order_decider())
  let ok = step_sender.send((), (OrderState::NotPlaced, PlaceOrder(2)))
  match ok {
    Ok(decision) => {
      assert_eq(decision.state_before(), OrderState::NotPlaced)
      assert_eq(decision.state_after(), OrderState::Placed(2))
      assert_eq(decision.events(), [OrderEvent::OrderPlaced(2)])
      assert_false(decision.is_terminal())
    }
    Err(_) => fail("expected Ok decision")
  }
  let rejecting_base : @mediator.Sender[
    Unit,
    Unit,
    @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
  ] = @mediator.sender((_ctx, _req) => {
    @eventing.CommandOutcome::Rejected(
      rejection=OrderRejection::AlreadyConfirmed,
    )
  })
  let rejecting = rejecting_base.use_(
    @eventing_mediator.reject_on_domain_rejection_sync(_ => {
      "order already confirmed"
    }),
  )
  let rejected_err : Result[
    @eventing.CommandOutcome[OrderState, OrderEvent, OrderRejection],
    Error,
  ] = Ok(rejecting.send((), ())) catch { err => Err(err) }
  assert_true(rejected_err is Err(@mediator.MediatorError::Rejected(_)))
}

///|
/// Cross-target acceptance scenario exercising `EntityManager` command
/// execution, warm state queries, reopen from persistence, two independent
/// streams, and idle retirement under virtual time on all four targets
/// (including `wasm-gc`).
pub async fn scenario_entity_manager_lifecycle() -> Unit {
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let clock = @actors_rt.TestClock::new()
  let options = @eventing_actors.EntityManagerOptions::default()
    .with_max_pending_per_stream(@eventing_actors.MaxPendingPerStream::parse(4))
    .with_max_concurrent_starts(@eventing_actors.MaxConcurrentStarts::parse(2))
    .with_idle_policy(
      @eventing_actors.IdlePolicy::RetireAfter(
        @lander_core.TimeLimit::millis(50),
      ),
    )
  @actors_rt.scope(clock~, scope => {
    let mgr = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=(key : String) => {
        @eventing.StreamId("order-\{key}") catch {
          _ => abort("valid stream id")
        }
      },
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_ids("acc-em"),
      options~,
    )
    let r1 = mgr.execute("a", PlaceOrder(3))
    let r2 = mgr.execute("b", PlaceOrder(9))
    assert_true(r1 is Accepted(state=Placed(3), ..))
    assert_true(r2 is Accepted(state=Placed(9), ..))
    assert_eq(mgr.state("a"), OrderState::Placed(3))
    assert_eq(mgr.state("b"), OrderState::Placed(9))
    // Idle retire both entities under virtual time, then recover from store.
    clock.advance(@lander_core.TimeLimit::millis(60))
    assert_eq(mgr.state("a"), OrderState::Placed(3))
    assert_true(
      mgr.execute("a", ConfirmOrder) is Accepted(state=Confirmed(3), ..),
    )
    mgr.stop()
  })
  // Reopen in a fresh manager verifies persisted state survives shutdown.
  @actors_rt.scope(scope => {
    let reopened = @eventing_actors.EntityManager::spawn(
      scope,
      resolve_key=(key : String) => {
        @eventing.StreamId("order-\{key}") catch {
          _ => abort("valid stream id")
        }
      },
      store~,
      decider=order_decider(),
      codec=order_codec(),
      id_generator=sequential_ids("acc-em-reopen"),
    )
    assert_eq(reopened.state("a"), OrderState::Confirmed(3))
    assert_eq(reopened.state("b"), OrderState::Placed(9))
    reopened.stop()
  })
}

///|
/// Cross-target acceptance scenario exercising bounded maintenance jobs and
/// archive jobs with caller-defined cursors, verification, holds, and clean
/// shutdown on all four targets (including `wasm-gc`).
pub async fn scenario_maintenance_and_archive_jobs() -> Unit {
  let maint_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let archive_done : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let evicted : Array[String] = []
  @eventing_hosting.with_eventing(eventing => {
    let maint = eventing.start_maintenance_job(
      @hosting.ServiceName::parse("acc-maintenance"),
      @eventing_hosting.MaintenanceJob::new(initial_cursor=0, run_pass=ctx => {
        let cur = ctx.cursor().unwrap_or(0)
        let step = ctx.budget().to_int()
        let next = cur + step
        let count = @eventing_bridge.EventCount::parse(step) catch {
          _ => @eventing_bridge.EventCount::zero()
        }
        if next < 20 {
          @eventing_hosting.MaintenancePassResult::Pending(
            cursor=Some(next),
            processed=count,
          )
        } else {
          @eventing_hosting.MaintenancePassResult::CaughtUp(
            cursor=Some(next),
            processed=count,
          )
        }
      }),
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_work_budget(@eventing_hosting.WorkBudget::parse(10))
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=status => {
        if status.last_cursor() == Some(20) {
          ignore(maint_done.try_put(()) catch { _ => false })
        }
      },
    )
    let archive = eventing.start_archive_job(
      @hosting.ServiceName::parse("acc-archive"),
      @eventing_hosting.ArchivePolicy::new(
        initial_cursor=0,
        select_eligible=_ctx => {
          @eventing_hosting.ArchiveSelection::Candidates(
            items=["ord-1", "ord-2"],
            next_cursor=Some(2),
            has_more=false,
          )
        },
        verify=(id, _) => {
          @eventing_hosting.ArchiveVerification::Verified(summary=id)
        },
        check_hold=(id, _, _) => {
          if id == "ord-2" {
            @eventing_hosting.EvictionDecision::Hold(reason="retained")
          } else {
            @eventing_hosting.EvictionDecision::AllowEviction
          }
        },
        evict=(id, _) => {
          evicted.push(id)
          @eventing_hosting.EvictionOutcome::Evicted
        },
      ),
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=(status, _) => {
        if status.last_cursor() == Some(2) {
          ignore(archive_done.try_put(()) catch { _ => false })
        }
      },
    )
    maint_done.get()
    archive_done.get()
    maint.stop()
    archive.stop()
    assert_eq(maint.status().last_cursor(), Some(20))
    assert_eq(maint.status().total_processed().to_int(), 20)
    assert_eq(evicted, ["ord-1"])
    assert_eq(archive.stats().evicted().to_int(), 1)
    assert_eq(archive.stats().skipped_held().to_int(), 1)
  })
}
