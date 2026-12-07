///|
priv enum WorkerSignal {
  Wake
  Stop
}

///|
/// Handle to a running hosted catch-up projection worker.
pub struct RunningProjection {
  priv service_name : @lander_hosting.ServiceName
  priv projection_name : @eventing.ProjectionName
  priv signal_queue : @runtime.Queue[WorkerSignal]
  priv stop_requested : Ref[Bool]
  priv status_ref : Ref[ProjectionServiceStatus]
  priv terminal_error_ref : Ref[@eventing.EventStoreError?]
  priv task : @runtime.Task[Unit]
}

///|
/// Return the `ProjectionName` processed by this worker.
pub fn RunningProjection::projection_name(
  self : RunningProjection,
) -> @eventing.ProjectionName {
  self.projection_name
}

///|
/// Return the hosted `ServiceName` of this worker.
pub fn RunningProjection::service_name(
  self : RunningProjection,
) -> @lander_hosting.ServiceName {
  self.service_name
}

///|
/// Return the current immutable `ProjectionServiceStatus` snapshot.
pub fn RunningProjection::status(
  self : RunningProjection,
) -> ProjectionServiceStatus {
  self.status_ref.val
}

///|
/// Return the terminal `@eventing.EventStoreError` that ended the worker, if
/// any.
pub fn RunningProjection::terminal_error(
  self : RunningProjection,
) -> @eventing.EventStoreError? {
  self.terminal_error_ref.val
}

///|
/// Signal the worker to run a catch-up pass immediately without blocking the
/// caller. Repeated wake calls coalesce inside the bounded capacity-1 signal
/// queue. Ignored after stop is requested.
pub fn RunningProjection::wake(self : RunningProjection) -> Unit {
  if self.stop_requested.val {
    return
  }
  ignore(self.signal_queue.try_put(WorkerSignal::Wake) catch { _ => false })
}

///|
fn RunningProjection::signal_stop(self : RunningProjection) -> Unit {
  self.stop_requested.val = true
  if !(self.signal_queue.try_put(WorkerSignal::Stop) catch { _ => false }) {
    // Replace any coalesced Wake sitting in the capacity-1 queue with Stop so
    // an idle or backing-off worker wakes immediately.
    ignore(self.signal_queue.try_get() catch { _ => None })
    ignore(self.signal_queue.try_put(WorkerSignal::Stop) catch { _ => false })
  }
}

///|
/// Wake the worker immediately, allow any in-flight batch to finish and persist
/// its checkpoint, and wait until the worker exits.
///
/// If the calling task is cancelled (for example by the host shutdown timeout),
/// the underlying worker task is cancelled via `defer self.task.cancel()`.
pub async fn RunningProjection::stop(self : RunningProjection) -> Unit {
  defer self.task.cancel()
  self.signal_stop()
  self.task.wait() catch {
    err if @runtime.is_being_cancelled() => raise err
    @runtime.WaitedTaskAlreadyCancelled => ()
    err => raise err
  }
}

///|
fn saturating_event_count(count : Int32) -> @eventing_bridge.EventCount {
  if count <= 0 {
    @eventing_bridge.EventCount::zero()
  } else {
    @eventing_bridge.EventCount::parse(count) catch {
      _ => @eventing_bridge.EventCount::zero()
    }
  }
}

///|
fn saturating_add_event_count(
  left : @eventing_bridge.EventCount,
  right : @eventing_bridge.EventCount,
) -> @eventing_bridge.EventCount {
  let sum = left.to_int().to_int64() + right.to_int().to_int64()
  let max_i64 = @int.MAX_VALUE.to_int64()
  let clamped = if sum > max_i64 { @int.MAX_VALUE } else { sum.to_int() }
  saturating_event_count(clamped)
}

///|
fn service_logger(
  logger : &@logging.Logger?,
  service : @lander_hosting.ServiceName,
  projection : @eventing.ProjectionName,
) -> &@logging.Logger? {
  match logger {
    Some(base) => {
      let with_service = @logging.with_property(
        base,
        "eventing.service",
        @json.Json::string(service.to_string()),
      )
      Some(@eventing_bridge.logger_with_projection(with_service, projection))
    }
    None => None
  }
}

///|
async fn[E] run_catch_up_pass(
  runner : @eventing.CatchUpRunner[E],
  mode : CatchUpMode,
  stop_requested : Ref[Bool],
) -> (
  @eventing_bridge.EventCount,
  @eventing.GlobalPosition?,
  @eventing.EventStoreError?,
) {
  match mode {
    SingleBatch =>
      try {
        let summary = runner.catch_up_once()
        (
          saturating_event_count(summary.events_processed()),
          summary.last_position(),
          None,
        )
      } catch {
        err => (@eventing_bridge.EventCount::zero(), None, Some(err))
      }
    DrainAll => {
      let page_limit = runner.batch_size().to_int()
      let mut total = @eventing_bridge.EventCount::zero()
      let mut last_position : @eventing.GlobalPosition? = None
      for ;; {
        let outcome : Result[
          @eventing.CatchUpSummary,
          @eventing.EventStoreError,
        ] = Ok(runner.catch_up_once()) catch { err => Err(err) }
        match outcome {
          Err(err) => return (total, last_position, Some(err))
          Ok(summary) => {
            let processed = summary.events_processed()
            total = saturating_add_event_count(
              total,
              saturating_event_count(processed),
            )
            if summary.last_position() is Some(pos) {
              last_position = Some(pos)
            }
            if processed < page_limit || stop_requested.val {
              return (total, last_position, None)
            }
          }
        }
      }
    }
  }
}

///|
/// Wait up to `delay` for a `WorkerSignal`. Returns `true` when stop is
/// requested, or `false` when the worker should run its next pass.
async fn wait_for_signal(
  signal_queue : @runtime.Queue[WorkerSignal],
  delay : @lander_core.TimeLimit,
  stop_requested : Ref[Bool],
  wake_interrupts~ : Bool,
) -> Bool {
  if stop_requested.val {
    return true
  }
  if wake_interrupts {
    match
      @runtime.with_timeout_opt(delay.to_millis(), () => signal_queue.get()) {
      Some(Stop) => true
      Some(Wake) => stop_requested.val
      None => stop_requested.val
    }
  } else {
    let deadline = @runtime.now() + delay.to_millis().to_int64()
    for ;; {
      if stop_requested.val {
        return true
      }
      let remaining = deadline - @runtime.now()
      if remaining <= 0L {
        return stop_requested.val
      }
      let wait_ms = if remaining > @int.MAX_VALUE.to_int64() {
        @int.MAX_VALUE
      } else {
        remaining.to_int()
      }
      match @runtime.with_timeout_opt(wait_ms, () => signal_queue.get()) {
        Some(Stop) => return true
        Some(Wake) => continue
        None => return stop_requested.val
      }
    }
  }
}

///|
/// Start a catch-up projection worker directly inside `self`.
///
/// Used by `projection_service` and directly by callers (including `wasm-gc`
/// programs running under `moonrockz/moon-lander-runtime/driver`).
///
/// When `options.startup_mode()` is `StartupMode::CatchUpBeforeReady`, an
/// initial `catch_up_all` pass runs before the background worker starts, and
/// store errors raise `ProjectionServiceError::StartupFailed`.
pub async fn[E] EventingScope::start_projection(
  self : EventingScope,
  service : @lander_hosting.ServiceName,
  runner : @eventing.CatchUpRunner[E],
  options~ : ProjectionServiceOptions = ProjectionServiceOptions::default(),
  logger? : &@logging.Logger,
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
  on_stop_host? : () -> Unit,
) -> RunningProjection {
  let projection_name = runner.projection_name()
  let scoped_logger = service_logger(logger, service, projection_name)
  let status_ref : Ref[ProjectionServiceStatus] = Ref(
    ProjectionServiceStatus::initial(service, projection_name),
  )
  let terminal_error_ref : Ref[@eventing.EventStoreError?] = Ref(None)
  if options.startup_mode() is StartupMode::CatchUpBeforeReady {
    let summary = runner.catch_up_all() catch {
      err => {
        let error_kind = @eventing_bridge.classify_store_error(err)
        let first = @eventing_bridge.AttemptCount::first()
        terminal_error_ref.val = Some(err)
        status_ref.val = {
          ..status_ref.val,
          state: ProjectionServiceState::Stopped(
            reason=@eventing_bridge.ProjectionStopReason::Failed(error_kind),
          ),
          last_error: Some(error_kind),
        }
        observer.record(
          @eventing_bridge.EventingTelemetryEvent::BatchFailed(
            projection=projection_name,
            error_kind~,
            consecutive_failures=first,
          ),
        )
        observer.record(
          @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
            projection=projection_name,
            reason=@eventing_bridge.ProjectionStopReason::Failed(error_kind),
          ),
        )
        if scoped_logger is Some(log) {
          let err_log = @logging.with_properties(
            log,
            @eventing_bridge.store_error_properties(err),
          )
          err_log.error(
            "{Service} failed startup catch-up for projection {Projection} ({ErrorKind})",
            [
              @json.Json::string(service.to_string()),
              @json.Json::string(projection_name.as_string()),
              @json.Json::string(error_kind.as_string()),
            ],
          )
        }
        raise ProjectionServiceError::StartupFailed(
          service~,
          projection=projection_name,
          error=err,
        )
      }
    }
    let processed = saturating_event_count(summary.events_processed())
    let updated_position = match summary.last_position() {
      Some(pos) => Some(pos)
      None => status_ref.val.last_position
    }
    status_ref.val = {
      ..status_ref.val,
      last_position: updated_position,
      last_batch_events: processed,
      total_events_processed: processed,
    }
    observer.record(
      @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
        projection=projection_name,
        events_processed=processed,
        last_position=updated_position,
      ),
    )
  }
  let signal_queue : @runtime.Queue[WorkerSignal] = @runtime.Queue(
    kind=@runtime.Kind::Blocking(1),
  )
  let stop_requested : Ref[Bool] = Ref(false)
  let wait_before_first_pass = options.startup_mode()
    is StartupMode::CatchUpBeforeReady
  let task = self.group.spawn(no_wait=true, allow_failure=true, () => {
    let stopped_recorded : Ref[Bool] = Ref(false)
    defer (if !stopped_recorded.val {
      stopped_recorded.val = true
      status_ref.val = {
        ..status_ref.val,
        state: ProjectionServiceState::Stopped(
          reason=@eventing_bridge.ProjectionStopReason::Cancelled,
        ),
      }
      observer.record(
        @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
          projection=projection_name,
          reason=@eventing_bridge.ProjectionStopReason::Cancelled,
        ),
      )
      if scoped_logger is Some(log) {
        log.info("{Service} cancelled projection {Projection}", [
          @json.Json::string(service.to_string()),
          @json.Json::string(projection_name.as_string()),
        ])
      }
    })
    let mut consecutive_failures : @eventing_bridge.AttemptCount? = None
    let mut first_iteration = true
    for ;; {
      if stop_requested.val {
        break
      }
      if first_iteration && wait_before_first_pass {
        first_iteration = false
        if wait_for_signal(
            signal_queue,
            options.poll_interval(),
            stop_requested,
            wake_interrupts=true,
          ) {
          break
        }
        continue
      }
      first_iteration = false
      let (processed, pass_position, maybe_error) = run_catch_up_pass(
        runner,
        options.catch_up_mode(),
        stop_requested,
      )
      let updated_position = match pass_position {
        Some(pos) => Some(pos)
        None => status_ref.val.last_position
      }
      let updated_total = saturating_add_event_count(
        status_ref.val.total_events_processed,
        processed,
      )
      match maybe_error {
        None => {
          consecutive_failures = None
          status_ref.val = {
            ..status_ref.val,
            state: ProjectionServiceState::Running,
            last_position: updated_position,
            last_batch_events: processed,
            total_events_processed: updated_total,
            last_error: None,
          }
          observer.record(
            @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
              projection=projection_name,
              events_processed=processed,
              last_position=updated_position,
            ),
          )
          if stop_requested.val {
            break
          }
          if wait_for_signal(
              signal_queue,
              options.poll_interval(),
              stop_requested,
              wake_interrupts=true,
            ) {
            break
          }
        }
        Some(err) => {
          if processed.to_int() > 0 {
            consecutive_failures = None
            observer.record(
              @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
                projection=projection_name,
                events_processed=processed,
                last_position=updated_position,
              ),
            )
          }
          let error_kind = @eventing_bridge.classify_store_error(err)
          let attempt = match consecutive_failures {
            None => @eventing_bridge.AttemptCount::first()
            Some(previous) => previous.next()
          }
          consecutive_failures = Some(attempt)
          observer.record(
            @eventing_bridge.EventingTelemetryEvent::BatchFailed(
              projection=projection_name,
              error_kind~,
              consecutive_failures=attempt,
            ),
          )
          let decision : @eventing_bridge.FailureDecision = if error_kind
            is Codec &&
            options.codec_failure_policy()
            is CodecFailurePolicy::StopImmediately {
            @eventing_bridge.FailureDecision::Stop
          } else {
            options.failure_policy().decide(consecutive_failures=attempt)
          }
          match decision {
            Stop => {
              let reason = @eventing_bridge.ProjectionStopReason::Failed(
                error_kind,
              )
              terminal_error_ref.val = Some(err)
              status_ref.val = {
                ..status_ref.val,
                state: ProjectionServiceState::Stopped(reason~),
                last_position: updated_position,
                last_batch_events: if processed.to_int() > 0 {
                  processed
                } else {
                  status_ref.val.last_batch_events
                },
                total_events_processed: updated_total,
                last_error: Some(error_kind),
              }
              stopped_recorded.val = true
              observer.record(
                @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
                  projection=projection_name,
                  reason~,
                ),
              )
              if scoped_logger is Some(log) {
                let err_log = @logging.with_properties(
                  log,
                  @eventing_bridge.store_error_properties(err),
                )
                err_log.error(
                  "{Service} projection {Projection} stopped after terminal failure {ErrorKind}",
                  [
                    @json.Json::string(service.to_string()),
                    @json.Json::string(projection_name.as_string()),
                    @json.Json::string(error_kind.as_string()),
                  ],
                )
              }
              if options.terminal_failure_mode()
                is TerminalFailureMode::StopHost &&
                on_stop_host is Some(stop_host) {
                stop_host()
              }
              return
            }
            Retry(delay~) => {
              status_ref.val = {
                ..status_ref.val,
                state: ProjectionServiceState::BackingOff(attempt~),
                last_position: updated_position,
                last_batch_events: if processed.to_int() > 0 {
                  processed
                } else {
                  status_ref.val.last_batch_events
                },
                total_events_processed: updated_total,
                last_error: Some(error_kind),
              }
              if scoped_logger is Some(log) {
                let err_log = @logging.with_properties(
                  log,
                  @eventing_bridge.store_error_properties(err),
                )
                err_log.warn(
                  "{Service} projection {Projection} batch failed with {ErrorKind} on consecutive failure {ConsecutiveFailures}",
                  [
                    @json.Json::string(service.to_string()),
                    @json.Json::string(projection_name.as_string()),
                    @json.Json::string(error_kind.as_string()),
                    @json.Json::number(attempt.to_int().to_double()),
                  ],
                )
              }
              if stop_requested.val {
                break
              }
              if wait_for_signal(
                  signal_queue,
                  delay,
                  stop_requested,
                  wake_interrupts=false,
                ) {
                break
              }
            }
          }
        }
      }
    }
    let reason = @eventing_bridge.ProjectionStopReason::GracefulStop
    status_ref.val = {
      ..status_ref.val,
      state: ProjectionServiceState::Stopped(reason~),
    }
    stopped_recorded.val = true
    observer.record(
      @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
        projection=projection_name,
        reason~,
      ),
    )
    if scoped_logger is Some(log) {
      log.info("{Service} stopped projection {Projection}", [
        @json.Json::string(service.to_string()),
        @json.Json::string(projection_name.as_string()),
      ])
    }
  })
  if scoped_logger is Some(log) {
    log.info("{Service} started projection {Projection}", [
      @json.Json::string(service.to_string()),
      @json.Json::string(projection_name.as_string()),
    ])
  }
  {
    service_name: service,
    projection_name,
    signal_queue,
    stop_requested,
    status_ref,
    terminal_error_ref,
    task,
  }
}

///|
/// Register a hosted catch-up projection service on `builder`.
///
/// The start hook constructs the `@eventing.CatchUpRunner[E]` from `context`
/// using `build` (raising `ProjectionServiceError::BuildFailed` on failure),
/// launches the catch-up worker in `eventing` according to `options`, and
/// passes the `RunningProjection` handle to `started`.
///
/// During host shutdown, the stop hook wakes the worker immediately, allows
/// any in-flight batch to finish and save its checkpoint, and respects the
/// host shutdown timeout. Under `TerminalFailureMode::StopHost`, a terminal
/// worker failure stops the host with `@lander_hosting.ExitCode::failure()` and
/// reports `ProjectionServiceError::WorkerFailed`.
pub fn[S, E] projection_service(
  builder : @lander_hosting.HostBuilder[S],
  eventing : EventingScope,
  name : &@lander_hosting.IntoServiceName,
  build : async (@lander_hosting.Context[S]) -> @eventing.CatchUpRunner[E],
  options~ : ProjectionServiceOptions = ProjectionServiceOptions::default(),
  logger? : &@logging.Logger,
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
  started~ : (RunningProjection) -> Unit = _ => (),
) -> @lander_hosting.HostBuilder[S] raise @lander_hosting.HostError {
  let service = name.into_service_name()
  let running : Ref[RunningProjection?] = Ref(None)
  @lander_hosting.service(
    builder,
    service,
    start=context => {
      let runner = build(context) catch {
        error if @runtime.is_being_cancelled() => raise error
        @lander_hosting.StopRequested => raise @lander_hosting.StopRequested
        cause => raise ProjectionServiceError::BuildFailed(service~, cause~)
      }
      let handle = eventing.start_projection(
        service,
        runner,
        options~,
        logger?,
        observer~,
        on_stop_host=() => {
          context.lifetime.stop_application(
            exit_code=@lander_hosting.ExitCode::failure(),
          )
        },
      )
      running.val = Some(handle)
      started(handle)
    },
    stop=_ => {
      guard running.val is Some(handle) else { return }
      running.val = None
      handle.stop()
      if options.terminal_failure_mode() is TerminalFailureMode::StopHost &&
        handle.terminal_error() is Some(error) {
        raise ProjectionServiceError::WorkerFailed(
          service~,
          projection=handle.projection_name(),
          error~,
        )
      }
    },
  )
}

///|
fn default_batch_size() -> @eventing.BatchSize {
  @eventing.BatchSize(64) catch {
    _ => abort("64 is a valid batch size")
  }
}

///|
fn[E] causal_metadata_for(
  stored : @eventing.StoredEvent[E],
) -> @eventing.EventMetadata {
  let correlation_id = stored.metadata().correlation_id()
  let causation_id : @eventing.CausationId? = Some(
    @eventing.CausationId(stored.event_id().as_string()),
  ) catch {
    _ => None
  }
  @eventing.EventMetadata(correlation_id?, causation_id?)
}

///|
/// Register a hosted catch-up reactor service on `builder`.
///
/// Builds a `@eventing.CatchUpRunner[E]` from `reactor`, `store`,
/// `checkpoints`, `codec`, and `dispatch`, propagating each triggering event's
/// `CorrelationId` and setting `CausationId` from `StoredEvent::event_id`,
/// then delegates full lifecycle management to `projection_service`.
pub fn[S, E, C, ES : @eventing.EventStore, CS : @eventing.CheckpointStore] reactor_service(
  builder : @lander_hosting.HostBuilder[S],
  eventing : EventingScope,
  name : &@lander_hosting.IntoServiceName,
  projection_name~ : @eventing.ProjectionName,
  store~ : ES,
  checkpoints~ : CS,
  codec~ : @eventing.EventCodec[E],
  reactor~ : @eventing.Reactor[E, C],
  dispatch~ : async (@lander_hosting.Context[S], C, @eventing.EventMetadata) -> Unit raise @eventing.EventStoreError,
  batch_size~ : @eventing.BatchSize = default_batch_size(),
  upcaster? : @eventing.Upcaster,
  stream_type? : @eventing.StreamType,
  options~ : ProjectionServiceOptions = ProjectionServiceOptions::default(),
  logger? : &@logging.Logger,
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
  started~ : (RunningProjection) -> Unit = _ => (),
) -> @lander_hosting.HostBuilder[S] raise @lander_hosting.HostError {
  projection_service(
    builder,
    eventing,
    name,
    context => {
      let handler = @eventing.ProjectionHandler(batch => {
        for stored in batch {
          let emitted = reactor.react(stored.data())
          if emitted.is_empty() {
            continue
          }
          let metadata = causal_metadata_for(stored)
          for command in emitted {
            dispatch(context, command, metadata)
          }
        }
      })
      @eventing.CatchUpRunner(
        store~,
        checkpoints~,
        projection_name~,
        batch_size~,
        codec~,
        handler~,
        upcaster?,
        stream_type?,
      )
    },
    options~,
    logger?,
    observer~,
    started~,
  )
}
