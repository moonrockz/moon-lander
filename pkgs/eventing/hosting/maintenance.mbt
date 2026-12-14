///|
/// Pure transition decision produced after one bounded maintenance pass.
priv enum MaintenanceStepOutcome[P] {
  WaitForNext(
    status~ : MaintenanceJobStatus[P],
    run_immediately~ : Bool,
    consecutive_failures~ : @eventing_bridge.AttemptCount?,
  )
  BackOff(
    status~ : MaintenanceJobStatus[P],
    delay~ : @lander_core.TimeLimit,
    consecutive_failures~ : @eventing_bridge.AttemptCount,
  )
  HaltRebuild(status~ : MaintenanceJobStatus[P], reason~ : String)
  HaltFailed(status~ : MaintenanceJobStatus[P], reason~ : String)
}

///|
/// Pure transition function updating `MaintenanceJobStatus[P]` from one pass
/// outcome without any I/O or scheduling side effects.
fn[P] apply_maintenance_pass(
  current : MaintenanceJobStatus[P],
  result : MaintenancePassResult[P],
  options : MaintenanceJobOptions,
  previous_failures : @eventing_bridge.AttemptCount?,
  wake_pending : Bool,
) -> MaintenanceStepOutcome[P] {
  let one = saturating_event_count(1)
  match result {
    CaughtUp(cursor~, processed~) => {
      let next_cursor = match cursor {
        Some(pos) => Some(pos)
        None => current.last_cursor
      }
      let next_status : MaintenanceJobStatus[P] = {
        ..current,
        state: MaintenanceJobState::Running,
        last_cursor: next_cursor,
        last_pass_processed: processed,
        total_processed: saturating_add_event_count(
          current.total_processed,
          processed,
        ),
        completed_passes: saturating_add_event_count(
          current.completed_passes,
          one,
        ),
        last_error: None,
      }
      WaitForNext(
        status=next_status,
        run_immediately=wake_pending,
        consecutive_failures=None,
      )
    }
    Pending(cursor~, processed~) => {
      let next_cursor = match cursor {
        Some(pos) => Some(pos)
        None => current.last_cursor
      }
      let next_status : MaintenanceJobStatus[P] = {
        ..current,
        state: MaintenanceJobState::Running,
        last_cursor: next_cursor,
        last_pass_processed: processed,
        total_processed: saturating_add_event_count(
          current.total_processed,
          processed,
        ),
        completed_passes: saturating_add_event_count(
          current.completed_passes,
          one,
        ),
        last_error: None,
      }
      let run_immediately = match options.schedule_mode() {
        MaintenanceScheduleMode::DrainPending => true
        MaintenanceScheduleMode::SinglePass => wake_pending
      }
      WaitForNext(
        status=next_status,
        run_immediately~,
        consecutive_failures=None,
      )
    }
    RebuildRequired(reason~) => {
      // Never advance last_cursor past a source divergence.
      let next_status : MaintenanceJobStatus[P] = {
        ..current,
        state: MaintenanceJobState::RebuildRequired(reason~),
        last_error: Some(reason),
      }
      HaltRebuild(status=next_status, reason~)
    }
    Failed(reason~) => {
      // Never advance last_cursor on a failed pass.
      let attempt = match previous_failures {
        None => @eventing_bridge.AttemptCount::first()
        Some(prev) => prev.next()
      }
      match options.failure_policy().decide(consecutive_failures=attempt) {
        @eventing_bridge.FailureDecision::Retry(delay~) => {
          let next_status : MaintenanceJobStatus[P] = {
            ..current,
            state: MaintenanceJobState::BackingOff(attempt~),
            last_error: Some(reason),
          }
          BackOff(status=next_status, delay~, consecutive_failures=attempt)
        }
        @eventing_bridge.FailureDecision::Stop => {
          let next_status : MaintenanceJobStatus[P] = {
            ..current,
            state: MaintenanceJobState::Stopped(
              reason=MaintenanceStopReason::Failed(reason~),
            ),
            last_error: Some(reason),
          }
          HaltFailed(status=next_status, reason~)
        }
      }
    }
  }
}

///|
/// Caller-supplied bounded maintenance job parameterized by source cursor `P`.
pub struct MaintenanceJob[P] {
  priv initial_cursor : P?
  priv run_pass : async (MaintenancePassContext[P]) -> MaintenancePassResult[P]
}

///|
/// Construct a typed `MaintenanceJob[P]` starting from optional durable
/// `initial_cursor` and running bounded passes via `run_pass`.
pub fn[P] MaintenanceJob::new(
  initial_cursor? : P,
  run_pass~ : async (MaintenancePassContext[P]) -> MaintenancePassResult[P],
) -> MaintenanceJob[P] {
  { initial_cursor, run_pass, }
}

///|
/// Handle to a running hosted maintenance job parameterized by cursor `P`.
pub struct RunningMaintenanceJob[P] {
  priv service_name : @lander_hosting.ServiceName
  priv signal_queue : @runtime.Queue[WorkerSignal]
  priv wake_pending : Ref[Bool]
  priv stop_requested : Ref[Bool]
  priv status_ref : Ref[MaintenanceJobStatus[P]]
  priv terminal_failure_ref : Ref[MaintenanceServiceError?]
  priv task : @runtime.Task[Unit]
}

///|
/// Return the hosted `ServiceName` of this maintenance job.
pub fn[P] RunningMaintenanceJob::service_name(
  self : RunningMaintenanceJob[P],
) -> @lander_hosting.ServiceName {
  self.service_name
}

///|
/// Return the current immutable `MaintenanceJobStatus[P]` snapshot.
pub fn[P] RunningMaintenanceJob::status(
  self : RunningMaintenanceJob[P],
) -> MaintenanceJobStatus[P] {
  self.status_ref.val
}

///|
/// Return the terminal `MaintenanceServiceError` that ended this worker, if
/// any.
pub fn[P] RunningMaintenanceJob::terminal_error(
  self : RunningMaintenanceJob[P],
) -> MaintenanceServiceError? {
  self.terminal_failure_ref.val
}

///|
/// Request a follow-up maintenance pass without blocking. Multiple wakes
/// arriving while a pass is active coalesce into at most one follow-up pass.
/// Ignored once shutdown begins.
pub fn[P] RunningMaintenanceJob::wake(self : RunningMaintenanceJob[P]) -> Unit {
  if self.stop_requested.val {
    return
  }
  self.wake_pending.val = true
  ignore(self.signal_queue.try_put(WorkerSignal::Wake) catch { _ => false })
}

///|
fn[P] RunningMaintenanceJob::signal_stop(
  self : RunningMaintenanceJob[P],
) -> Unit {
  self.stop_requested.val = true
  self.wake_pending.val = false
  if !(self.signal_queue.try_put(WorkerSignal::Stop) catch { _ => false }) {
    ignore(self.signal_queue.try_get() catch { _ => None })
    ignore(self.signal_queue.try_put(WorkerSignal::Stop) catch { _ => false })
  }
}

///|
/// Stop scheduling new passes, wake an idle or backing-off worker immediately,
/// and wait for any active pass to finish and join. If the caller is cancelled
/// (for example by a host shutdown timeout), the worker task is cancelled.
pub async fn[P] RunningMaintenanceJob::stop(
  self : RunningMaintenanceJob[P],
) -> Unit {
  defer self.task.cancel()
  self.signal_stop()
  self.task.wait() catch {
    err if @runtime.is_being_cancelled() => raise err
    @runtime.WaitedTaskAlreadyCancelled => ()
    err => raise err
  }
}

///|
/// Start a bounded maintenance job inside `self`.
///
/// The worker executes at most one pass at a time, passes `clock.now()`,
/// `options.work_budget()`, and the last durably committed cursor `P?` into
/// each pass, coalesces wakes that arrive during a pass, halts without
/// advancing on `RebuildRequired`, and respects `options.failure_policy()` on
/// `Failed`.
pub fn[P] EventingScope::start_maintenance_job(
  self : EventingScope,
  service : @lander_hosting.ServiceName,
  job : MaintenanceJob[P],
  options~ : MaintenanceJobOptions = MaintenanceJobOptions::default(),
  clock~ : @eventing.Clock = runtime_clock(),
  on_pass~ : (MaintenanceJobStatus[P]) -> Unit = _ => (),
  on_stop_host? : () -> Unit,
) -> RunningMaintenanceJob[P] {
  let status_ref : Ref[MaintenanceJobStatus[P]] = Ref(
    MaintenanceJobStatus::initial(service, job.initial_cursor),
  )
  let terminal_failure_ref : Ref[MaintenanceServiceError?] = Ref(None)
  let signal_queue : @runtime.Queue[WorkerSignal] = @runtime.Queue(
    kind=@runtime.Kind::Blocking(1),
  )
  let wake_pending : Ref[Bool] = Ref(false)
  let stop_requested : Ref[Bool] = Ref(false)
  let task = self.group.spawn(no_wait=true, allow_failure=true, () => {
    let stopped_recorded : Ref[Bool] = Ref(false)
    defer (if !stopped_recorded.val {
      stopped_recorded.val = true
      status_ref.val = {
        ..status_ref.val,
        state: MaintenanceJobState::Stopped(
          reason=MaintenanceStopReason::Cancelled,
        ),
      }
      on_pass(status_ref.val)
    })
    let mut consecutive_failures : @eventing_bridge.AttemptCount? = None
    let mut first_iteration = true
    for ;; {
      if stop_requested.val {
        break
      }
      if first_iteration && !options.run_on_start() {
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
      // Clear any wake signal that triggered this pass; wakes arriving while
      // `run_pass` executes will re-set `wake_pending` and coalesce to one
      // follow-up pass.
      wake_pending.val = false
      ignore(signal_queue.try_get() catch { _ => None })
      let ctx = MaintenancePassContext::new(
        now=clock.now(),
        budget=options.work_budget(),
        cursor=status_ref.val.last_cursor,
      )
      let pass_result = (job.run_pass)(ctx) catch {
        err if @runtime.is_being_cancelled() => raise err
        _ =>
          MaintenancePassResult::Failed(
            reason="maintenance pass raised an error",
          )
      }
      if @runtime.is_being_cancelled() {
        return
      }
      let next_step = apply_maintenance_pass(
        status_ref.val,
        pass_result,
        options,
        consecutive_failures,
        wake_pending.val,
      )
      match next_step {
        WaitForNext(status~, run_immediately~, consecutive_failures=next_fail) => {
          status_ref.val = status
          consecutive_failures = next_fail
          on_pass(status)
          if stop_requested.val {
            break
          }
          if run_immediately {
            @runtime.pause()
            continue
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
        BackOff(status~, delay~, consecutive_failures=next_fail) => {
          status_ref.val = status
          consecutive_failures = Some(next_fail)
          on_pass(status)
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
        HaltRebuild(status~, reason~) => {
          status_ref.val = status
          stopped_recorded.val = true
          terminal_failure_ref.val = Some(
            MaintenanceServiceError::RebuildRequired(service~, reason~),
          )
          on_pass(status)
          if options.terminal_failure_mode() is TerminalFailureMode::StopHost &&
            on_stop_host is Some(stop_host) {
            stop_host()
          }
          return
        }
        HaltFailed(status~, reason~) => {
          status_ref.val = status
          stopped_recorded.val = true
          terminal_failure_ref.val = Some(
            MaintenanceServiceError::WorkerFailed(service~, reason~),
          )
          on_pass(status)
          if options.terminal_failure_mode() is TerminalFailureMode::StopHost &&
            on_stop_host is Some(stop_host) {
            stop_host()
          }
          return
        }
      }
    }
    status_ref.val = {
      ..status_ref.val,
      state: MaintenanceJobState::Stopped(
        reason=MaintenanceStopReason::GracefulStop,
      ),
    }
    stopped_recorded.val = true
    on_pass(status_ref.val)
  })
  {
    service_name: service,
    signal_queue,
    wake_pending,
    stop_requested,
    status_ref,
    terminal_failure_ref,
    task,
  }
}

///|
/// Register a hosted bounded maintenance job service on `builder`.
///
/// The start hook constructs `MaintenanceJob[P]` from `context` using `build`
/// (raising `MaintenanceServiceError::BuildFailed` on failure) and starts it
/// inside `eventing`. During host shutdown, the stop hook stops scheduling new
/// passes, joins the active pass under the host shutdown timeout, and reports
/// terminal worker or rebuild failures under `TerminalFailureMode::StopHost`.
pub fn[S, P] maintenance_service(
  builder : @lander_hosting.HostBuilder[S],
  eventing : EventingScope,
  name : &@lander_hosting.IntoServiceName,
  build : async (@lander_hosting.Context[S]) -> MaintenanceJob[P],
  options~ : MaintenanceJobOptions = MaintenanceJobOptions::default(),
  clock~ : @eventing.Clock = runtime_clock(),
  on_pass~ : (MaintenanceJobStatus[P]) -> Unit = _ => (),
  started~ : (RunningMaintenanceJob[P]) -> Unit = _ => (),
) -> @lander_hosting.HostBuilder[S] raise @lander_hosting.HostError {
  let service = name.into_service_name()
  let running : Ref[RunningMaintenanceJob[P]?] = Ref(None)
  @lander_hosting.service(
    builder,
    service,
    start=context => {
      let job = build(context) catch {
        error if @runtime.is_being_cancelled() => raise error
        @lander_hosting.StopRequested => raise @lander_hosting.StopRequested
        cause => raise MaintenanceServiceError::BuildFailed(service~, cause~)
      }
      let handle = eventing.start_maintenance_job(
        service,
        job,
        options~,
        clock~,
        on_pass~,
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
        raise error
      }
    },
  )
}
