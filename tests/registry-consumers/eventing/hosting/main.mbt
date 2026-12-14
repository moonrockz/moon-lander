///|
enum Ev {
  Item(String)
}

///|
async fn demo() -> Unit {
  let item_type = @eventing.EventType("item.recorded")
  let codec : @eventing.EventCodec[Ev] = @eventing.EventCodec(
    encode=ev => {
      let Item(name) = ev
      @eventing.EncodedEvent(
        event_type=item_type,
        payload=@eventing.Payload::Json(@json.Json::string(name)),
      )
    },
    decode=(event_type, payload) => {
      match (event_type.as_string(), payload) {
        ("item.recorded", @eventing.Payload::Json(String(name))) => Item(name)
        _ => raise @eventing.CodecError::UnknownEventType(event_type~)
      }
    },
  )
  let store = @eventing_mem.InMemoryEventStore(
    clock=@eventing_hosting.runtime_clock(),
  )
  let checkpoints = @eventing_mem.InMemoryCheckpointStore()
  let encoded = codec.encode(Item("widget"))
  ignore(
    store.append_sync(
      @eventing.StreamId("items-1"),
      @eventing.ExpectedVersion::Any,
      [encoded.to_proposed_event(event_id=@eventing.EventId("evt-1"))],
    ),
  )
  let seen : Array[String] = []
  let done : @lander_runtime.Queue[Unit] = @lander_runtime.Queue(kind=Unbounded)
  @eventing_hosting.with_eventing(eventing => {
    let builder : @lander_hosting.HostBuilder[Unit] = @lander_hosting.builder(
      @lander_core.AppName::parse("eventing-consumer"),
      [],
    )
    let _ = @eventing_hosting.projection_service(
      builder,
      eventing,
      "items-proj",
      _ctx => {
        @eventing.CatchUpRunner(
          store~,
          checkpoints~,
          projection_name=@eventing.ProjectionName("items-proj"),
          batch_size=@eventing.BatchSize(16),
          codec~,
          handler=@eventing.ProjectionHandler(_ => ()),
        )
      },
    )
    let runner = @eventing.CatchUpRunner(
      store~,
      checkpoints~,
      projection_name=@eventing.ProjectionName("items-worker"),
      batch_size=@eventing.BatchSize(16),
      codec~,
      handler=@eventing.ProjectionHandler(batch => {
        for stored in batch {
          let Item(name) = stored.data()
          seen.push(name)
        }
        if !seen.is_empty() {
          ignore(done.try_put(()) catch { _ => false })
        }
      }),
    )
    let handle = eventing.start_projection(
      @lander_hosting.ServiceName::parse("items-worker"),
      runner,
      options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
        @lander_core.TimeLimit::seconds(60),
      ),
    )
    done.get()
    handle.stop()
    guard seen == ["widget"] else { abort("expected widget") }
    guard handle.status().state() ==
      @eventing_hosting.ProjectionServiceState::Stopped(
        reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
      ) else {
      abort("expected GracefulStop")
    }
    let maint_done : @lander_runtime.Queue[Unit] = @lander_runtime.Queue(
      kind=Unbounded,
    )
    let maint_handle = eventing.start_maintenance_job(
      @lander_hosting.ServiceName::parse("items-maintenance"),
      @eventing_hosting.MaintenanceJob::new(initial_cursor=0, run_pass=_ctx => {
        @eventing_hosting.MaintenancePassResult::CaughtUp(
          cursor=Some(1),
          processed=@eventing_bridge.EventCount::parse(1) catch {
            _ => @eventing_bridge.EventCount::zero()
          },
        )
      }),
      options=@eventing_hosting.MaintenanceJobOptions::default()
        .with_work_budget(@eventing_hosting.WorkBudget::parse(4))
        .with_poll_interval(@lander_core.TimeLimit::seconds(60))
        .with_terminal_failure_mode(
          @eventing_hosting.TerminalFailureMode::StopServiceOnly,
        ),
      on_pass=status => {
        if status.last_cursor() == Some(1) {
          ignore(maint_done.try_put(()) catch { _ => false })
        }
      },
    )
    maint_done.get()
    maint_handle.stop()
    guard maint_handle.status().last_cursor() == Some(1) else {
      abort("expected maintenance cursor 1")
    }
  })
}
