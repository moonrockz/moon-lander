///|
/// Catch-up strategy used by a `ProjectionActor` on each `Poll` or `Wake`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CatchUpMode {
  /// Process at most one batch per poll via `CatchUpRunner::catch_up_once`.
  SingleBatch
  /// Drain all available batches per poll via `CatchUpRunner::catch_up_all`.
  DrainAll
}

///|
pub extend CatchUpMode with Eq::{equal, not_equal}

///|
pub extend CatchUpMode with Hash::{hash, hash_combine}

///|
pub extend CatchUpMode with @debug.Debug::{to_repr}

///|
/// Policy controlling how a `ProjectionActor` reacts to
/// `@eventing.EventStoreError::CodecError`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CodecFailurePolicy {
  /// Stop the projection actor immediately without retrying codec errors.
  StopImmediately
  /// Handle codec errors with the configured `FailurePolicy`.
  FollowFailurePolicy
}

///|
pub extend CodecFailurePolicy with Eq::{equal, not_equal}

///|
pub extend CodecFailurePolicy with Hash::{hash, hash_combine}

///|
pub extend CodecFailurePolicy with @debug.Debug::{to_repr}

///|
/// Message protocol processed by a supervised `ProjectionActor`.
pub(all) enum ProjectionMessage {
  /// Trigger a scheduled catch-up pass.
  Poll
  /// Trigger an immediate catch-up pass while `Running` without waiting for
  /// the poll timer. Ignored while `BackingOff` so write bursts do not bypass
  /// backoff delays or exhaust `FailureLimit`.
  Wake
  /// Query the current `ProjectionStatus` snapshot.
  Status(reply~ : @actors_rt.Reply[ProjectionStatus])
  /// Cancel timers, finish any in-flight batch, and stop cleanly.
  Stop(reply~ : @actors_rt.Reply[Unit]?)
}

///|
/// Lifecycle state of a supervised `ProjectionActor`.
#derive(Eq, @debug.Debug)
pub(all) enum ProjectionActorState {
  /// The projection is healthy and polling on its normal interval.
  Running
  /// The projection encountered store failures and is waiting for backoff
  /// attempt `attempt`.
  BackingOff(attempt~ : @eventing_bridge.AttemptCount)
  /// The projection stopped for `reason`.
  Stopped(reason~ : @eventing_bridge.ProjectionStopReason)
}

///|
pub extend ProjectionActorState with Eq::{equal, not_equal}

///|
pub extend ProjectionActorState with @debug.Debug::{to_repr}

///|
/// Immutable status snapshot reported by `ProjectionActor::status` and
/// `ProjectionActor::join`.
#derive(Eq, @debug.Debug)
pub struct ProjectionStatus {
  priv projection_name : @eventing.ProjectionName
  priv state : ProjectionActorState
  priv last_position : @eventing.GlobalPosition?
  priv last_batch_events : @eventing_bridge.EventCount
  priv total_events_processed : @eventing_bridge.EventCount
  priv last_error : @eventing_bridge.EventStoreErrorKind?
}

///|
pub extend ProjectionStatus with Eq::{equal, not_equal}

///|
pub extend ProjectionStatus with @debug.Debug::{to_repr}

///|
fn ProjectionStatus::initial(
  projection_name : @eventing.ProjectionName,
) -> ProjectionStatus {
  {
    projection_name,
    state: ProjectionActorState::Running,
    last_position: None,
    last_batch_events: @eventing_bridge.EventCount::zero(),
    total_events_processed: @eventing_bridge.EventCount::zero(),
    last_error: None,
  }
}

///|
/// Return the `ProjectionName` tracked by this status snapshot.
pub fn ProjectionStatus::projection_name(
  self : ProjectionStatus,
) -> @eventing.ProjectionName {
  self.projection_name
}

///|
/// Return the current lifecycle state of the projection actor.
pub fn ProjectionStatus::state(self : ProjectionStatus) -> ProjectionActorState {
  self.state
}

///|
/// Return the last committed `GlobalPosition`, or `None` if no checkpoint has
/// been observed yet.
pub fn ProjectionStatus::last_position(
  self : ProjectionStatus,
) -> @eventing.GlobalPosition? {
  self.last_position
}

///|
/// Return the number of events processed in the most recent successful pass.
pub fn ProjectionStatus::last_batch_events(
  self : ProjectionStatus,
) -> @eventing_bridge.EventCount {
  self.last_batch_events
}

///|
/// Return the cumulative number of events processed by this actor instance
/// (saturating at `@int.MAX_VALUE`).
pub fn ProjectionStatus::total_events_processed(
  self : ProjectionStatus,
) -> @eventing_bridge.EventCount {
  self.total_events_processed
}

///|
/// Return the classification of the most recent store error, or `None` when
/// healthy.
pub fn ProjectionStatus::last_error(
  self : ProjectionStatus,
) -> @eventing_bridge.EventStoreErrorKind? {
  self.last_error
}

///|
/// Return the consecutive failure count while backing off, or `None` when not
/// backing off.
pub fn ProjectionStatus::consecutive_failures(
  self : ProjectionStatus,
) -> @eventing_bridge.AttemptCount? {
  match self.state {
    BackingOff(attempt~) => Some(attempt)
    Running | Stopped(_) => None
  }
}

///|
/// Immutable configuration options for a supervised `ProjectionActor`.
#derive(Eq, @debug.Debug)
pub struct ProjectionOptions {
  priv poll_interval : @lander_core.TimeLimit
  priv catch_up_mode : CatchUpMode
  priv failure_policy : @eventing_bridge.FailurePolicy
  priv codec_failure_policy : CodecFailurePolicy
  priv poll_on_start : Bool
}

///|
pub extend ProjectionOptions with Eq::{equal, not_equal}

///|
pub extend ProjectionOptions with @debug.Debug::{to_repr}

///|
/// Construct default `ProjectionOptions`: 1 second poll interval, `DrainAll`
/// catch-up mode, `RetryForever(BackoffPolicy::default())`,
/// `CodecFailurePolicy::StopImmediately`, and immediate poll on startup.
pub fn ProjectionOptions::default() -> ProjectionOptions {
  let poll_interval = @lander_core.TimeLimit::seconds(1) catch {
    _ => abort("1 second is a valid time limit")
  }
  {
    poll_interval,
    catch_up_mode: CatchUpMode::DrainAll,
    failure_policy: @eventing_bridge.FailurePolicy::RetryForever(
      @eventing_bridge.BackoffPolicy::default(),
    ),
    codec_failure_policy: CodecFailurePolicy::StopImmediately,
    poll_on_start: true,
  }
}

///|
/// Return the configured steady-state poll interval.
pub fn ProjectionOptions::poll_interval(
  self : ProjectionOptions,
) -> @lander_core.TimeLimit {
  self.poll_interval
}

///|
/// Return the configured `CatchUpMode`.
pub fn ProjectionOptions::catch_up_mode(
  self : ProjectionOptions,
) -> CatchUpMode {
  self.catch_up_mode
}

///|
/// Return the configured `FailurePolicy`.
pub fn ProjectionOptions::failure_policy(
  self : ProjectionOptions,
) -> @eventing_bridge.FailurePolicy {
  self.failure_policy
}

///|
/// Return the configured `CodecFailurePolicy`.
pub fn ProjectionOptions::codec_failure_policy(
  self : ProjectionOptions,
) -> CodecFailurePolicy {
  self.codec_failure_policy
}

///|
/// Return whether the actor schedules an immediate poll upon startup.
pub fn ProjectionOptions::poll_on_start(self : ProjectionOptions) -> Bool {
  self.poll_on_start
}

///|
/// Return a new `ProjectionOptions` with `poll_interval`, leaving `self`
/// unchanged.
pub fn ProjectionOptions::with_poll_interval(
  self : ProjectionOptions,
  poll_interval : @lander_core.TimeLimit,
) -> ProjectionOptions {
  { ..self, poll_interval, }
}

///|
/// Return a new `ProjectionOptions` with `catch_up_mode`, leaving `self`
/// unchanged.
pub fn ProjectionOptions::with_catch_up_mode(
  self : ProjectionOptions,
  catch_up_mode : CatchUpMode,
) -> ProjectionOptions {
  { ..self, catch_up_mode, }
}

///|
/// Return a new `ProjectionOptions` with `failure_policy`, leaving `self`
/// unchanged.
pub fn ProjectionOptions::with_failure_policy(
  self : ProjectionOptions,
  failure_policy : @eventing_bridge.FailurePolicy,
) -> ProjectionOptions {
  { ..self, failure_policy, }
}

///|
/// Return a new `ProjectionOptions` with `codec_failure_policy`, leaving `self`
/// unchanged.
pub fn ProjectionOptions::with_codec_failure_policy(
  self : ProjectionOptions,
  codec_failure_policy : CodecFailurePolicy,
) -> ProjectionOptions {
  { ..self, codec_failure_policy, }
}

///|
/// Return a new `ProjectionOptions` with `poll_on_start`, leaving `self`
/// unchanged.
pub fn ProjectionOptions::with_poll_on_start(
  self : ProjectionOptions,
  poll_on_start : Bool,
) -> ProjectionOptions {
  { ..self, poll_on_start, }
}

///|
#derive(Eq, Hash)
priv enum ProjectionTimerKey {
  PollTimer
  BackoffTimer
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
fn cancel_projection_timers(
  timers : @actors_rt.Timers[ProjectionMessage, ProjectionTimerKey],
) -> Unit {
  timers.cancel(PollTimer)
  timers.cancel(BackoffTimer)
}

///|
fn schedule_projection_timer(
  timers : @actors_rt.Timers[ProjectionMessage, ProjectionTimerKey],
  key : ProjectionTimerKey,
  delay : @lander_core.TimeLimit,
) -> Bool {
  cancel_projection_timers(timers)
  try {
    timers.start_single(key, delay, ProjectionMessage::Poll)
    true
  } catch {
    _ => false
  }
}

///|
/// Send-only handle for communicating with a supervised `ProjectionActor`.
pub struct ProjectionActorRef {
  priv projection_name : @eventing.ProjectionName
  priv actor_ref : @actors_rt.ActorRef[ProjectionMessage]
  priv stop_requested : Ref[Bool]
}

///|
/// Return the `ProjectionName` owned by this projection actor.
pub fn ProjectionActorRef::projection_name(
  self : ProjectionActorRef,
) -> @eventing.ProjectionName {
  self.projection_name
}

///|
/// Return the underlying actor address.
pub fn ProjectionActorRef::address(
  self : ProjectionActorRef,
) -> @actors_rt.ActorAddress {
  self.actor_ref.address()
}

///|
/// Return the raw `@actors_rt.ActorRef` for the projection message protocol.
pub fn ProjectionActorRef::actor_ref(
  self : ProjectionActorRef,
) -> @actors_rt.ActorRef[ProjectionMessage] {
  self.actor_ref
}

///|
/// Return a `@actors_rt.Subject` targeting this projection actor.
pub fn ProjectionActorRef::to_subject(
  self : ProjectionActorRef,
) -> @actors_rt.Subject[ProjectionMessage] {
  self.actor_ref.to_subject()
}

///|
/// Wake the projection actor without blocking on a full mailbox so it runs a
/// catch-up pass immediately when `Running`. Ignored while `BackingOff` so
/// external notifications do not bypass backoff delays.
pub fn ProjectionActorRef::wake(
  self : ProjectionActorRef,
) -> @actors_policy.Admission {
  self.actor_ref.try_send(ProjectionMessage::Wake)
}

///|
/// Query the current `ProjectionStatus` snapshot under `timeout`.
pub async fn ProjectionActorRef::status(
  self : ProjectionActorRef,
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> ProjectionStatus {
  self.actor_ref.ask(reply => ProjectionMessage::Status(reply~), timeout~)
}

///|
/// Request graceful stop, wait for active timers to cancel and any in-flight
/// batch to finish, and return once the actor replies.
pub async fn ProjectionActorRef::stop(
  self : ProjectionActorRef,
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> Unit {
  self.stop_requested.val = true
  self.actor_ref.ask(
    reply => ProjectionMessage::Stop(reply=Some(reply)),
    timeout~,
  )
}

///|
/// Send a non-blocking graceful stop request without waiting for a reply.
pub fn ProjectionActorRef::request_stop(
  self : ProjectionActorRef,
) -> @actors_policy.Admission {
  self.stop_requested.val = true
  self.actor_ref.try_send(ProjectionMessage::Stop(reply=None))
}

///|
/// Owner handle of a timer-driven supervised `ProjectionActor`.
pub struct ProjectionActor {
  priv projection_name : @eventing.ProjectionName
  priv actor : @actors_rt.Actor[ProjectionMessage, ProjectionStatus]
  priv stop_requested : Ref[Bool]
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
        let summary_outcome : Result[
          @eventing.CatchUpSummary,
          @eventing.EventStoreError,
        ] = Ok(runner.catch_up_once()) catch { err => Err(err) }
        match summary_outcome {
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
/// Spawn a timer-driven supervised `ProjectionActor` inside `scope` wrapping
/// `runner`.
///
/// Timers use `ActorContext::timers()` exclusively so polling intervals,
/// `wake()`, exponential backoff, recovery resets, and `FailureLimit` stops
/// run deterministically under `@actors_rt.TestClock`.
pub fn[E] ProjectionActor::spawn(
  scope : @actors_rt.Scope,
  runner : @eventing.CatchUpRunner[E],
  options~ : ProjectionOptions = ProjectionOptions::default(),
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
  on_failure? : (@eventing.EventStoreError) -> Unit,
  mailbox~ : @actors_policy.MailboxPolicy = @actors_policy.MailboxPolicy::default(),
  name? : @actors_policy.ActorName,
  on_stop? : async () -> Unit,
  cleanup_limit? : @lander_core.TimeLimit,
) -> ProjectionActor raise @actors_rt.ActorError {
  let projection_name = runner.projection_name()
  let stop_requested = Ref(false)
  let actor = scope.spawn(mailbox~, name?, on_stop?, cleanup_limit?, context => {
    let timers : @actors_rt.Timers[ProjectionMessage, ProjectionTimerKey] = context.timers()
    if !options.poll_on_start {
      timers.start_single(
        PollTimer,
        options.poll_interval,
        ProjectionMessage::Poll,
      )
    }
    let initial = ProjectionStatus::initial(projection_name)
    let latest = Ref(initial)
    @actors_rt.receive_loop(initial, (current, message) => {
      match message {
        Poll | Wake if stop_requested.val => {
          cancel_projection_timers(timers)
          @actors_rt.Next::Continue(current)
        }
        Wake if current.state is BackingOff(_) =>
          @actors_rt.Next::Continue(current)
        Poll | Wake => {
          cancel_projection_timers(timers)
          let (batch_events, pass_position, pass_error) = run_catch_up_pass(
            runner,
            options.catch_up_mode,
            stop_requested,
          )
          let total_events = saturating_add_event_count(
            current.total_events_processed,
            batch_events,
          )
          let last_position = match pass_position {
            Some(pos) => Some(pos)
            None => current.last_position
          }
          match pass_error {
            None => {
              let next_status : ProjectionStatus = {
                projection_name,
                state: ProjectionActorState::Running,
                last_position,
                last_batch_events: batch_events,
                total_events_processed: total_events,
                last_error: None,
              }
              latest.val = next_status
              observer.record(
                @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
                  projection=projection_name,
                  events_processed=batch_events,
                  last_position=pass_position,
                ),
              )
              if stop_requested.val {
                cancel_projection_timers(timers)
                @actors_rt.Next::Continue(next_status)
              } else if schedule_projection_timer(
                  timers,
                  PollTimer,
                  options.poll_interval,
                ) {
                @actors_rt.Next::Continue(next_status)
              } else {
                let cancelled = @eventing_bridge.ProjectionStopReason::Cancelled
                let stopped : ProjectionStatus = {
                  ..next_status,
                  state: ProjectionActorState::Stopped(reason=cancelled),
                }
                latest.val = stopped
                observer.record(
                  @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
                    projection=projection_name,
                    reason=cancelled,
                  ),
                )
                @actors_rt.Next::Stop
              }
            }
            Some(store_error) => {
              let progressed : ProjectionStatus = if batch_events.to_int() > 0 {
                {
                  ..current,
                  last_position,
                  last_batch_events: batch_events,
                  total_events_processed: total_events,
                }
              } else {
                current
              }
              let error_kind = @eventing_bridge.classify_store_error(
                store_error,
              )
              let consecutive_failures = match progressed.state {
                BackingOff(attempt~) => attempt.next()
                Running | Stopped(_) => @eventing_bridge.AttemptCount::first()
              }
              observer.record(
                @eventing_bridge.EventingTelemetryEvent::BatchFailed(
                  projection=projection_name,
                  error_kind~,
                  consecutive_failures~,
                ),
              )
              let stop_for_codec = error_kind ==
                @eventing_bridge.EventStoreErrorKind::Codec &&
                options.codec_failure_policy ==
                CodecFailurePolicy::StopImmediately
              let decision : @eventing_bridge.FailureDecision = if stop_for_codec {
                @eventing_bridge.FailureDecision::Stop
              } else {
                options.failure_policy.decide(consecutive_failures~)
              }
              match decision {
                Retry(delay~) => {
                  let next_status : ProjectionStatus = {
                    ..progressed,
                    state: ProjectionActorState::BackingOff(
                      attempt=consecutive_failures,
                    ),
                    last_error: Some(error_kind),
                  }
                  latest.val = next_status
                  if stop_requested.val {
                    cancel_projection_timers(timers)
                    @actors_rt.Next::Continue(next_status)
                  } else if schedule_projection_timer(
                      timers,
                      BackoffTimer,
                      delay,
                    ) {
                    @actors_rt.Next::Continue(next_status)
                  } else {
                    let cancelled = @eventing_bridge.ProjectionStopReason::Cancelled
                    let stopped : ProjectionStatus = {
                      ..next_status,
                      state: ProjectionActorState::Stopped(reason=cancelled),
                    }
                    latest.val = stopped
                    observer.record(
                      @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
                        projection=projection_name,
                        reason=cancelled,
                      ),
                    )
                    @actors_rt.Next::Stop
                  }
                }
                Stop => {
                  cancel_projection_timers(timers)
                  let reason = @eventing_bridge.ProjectionStopReason::Failed(
                    error_kind,
                  )
                  let stopped : ProjectionStatus = {
                    ..progressed,
                    state: ProjectionActorState::Stopped(reason~),
                    last_error: Some(error_kind),
                  }
                  latest.val = stopped
                  observer.record(
                    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
                      projection=projection_name,
                      reason~,
                    ),
                  )
                  if on_failure is Some(callback) {
                    callback(store_error)
                  }
                  @actors_rt.Next::Stop
                }
              }
            }
          }
        }
        Status(reply~) => {
          ignore(reply.send(current))
          @actors_rt.Next::Continue(current)
        }
        Stop(reply~) => {
          cancel_projection_timers(timers)
          let reason = @eventing_bridge.ProjectionStopReason::GracefulStop
          let stopped : ProjectionStatus = {
            ..current,
            state: ProjectionActorState::Stopped(reason~),
          }
          latest.val = stopped
          observer.record(
            @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
              projection=projection_name,
              reason~,
            ),
          )
          if reply is Some(r) {
            ignore(r.send(()))
          }
          @actors_rt.Next::Stop
        }
      }
    }).map(_ => {
      cancel_projection_timers(timers)
      match latest.val.state {
        Stopped(_) => latest.val
        Running | BackingOff(_) => {
          let reason = @eventing_bridge.ProjectionStopReason::GracefulStop
          let stopped : ProjectionStatus = {
            ..latest.val,
            state: ProjectionActorState::Stopped(reason~),
          }
          latest.val = stopped
          observer.record(
            @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
              projection=projection_name,
              reason~,
            ),
          )
          stopped
        }
      }
    })
  })
  if options.poll_on_start {
    ignore(actor.try_send(ProjectionMessage::Poll))
  }
  { projection_name, actor, stop_requested, }
}

///|
/// Return the `ProjectionName` owned by this projection actor.
pub fn ProjectionActor::projection_name(
  self : ProjectionActor,
) -> @eventing.ProjectionName {
  self.projection_name
}

///|
/// Return the underlying actor address.
pub fn ProjectionActor::address(
  self : ProjectionActor,
) -> @actors_rt.ActorAddress {
  self.actor.address()
}

///|
/// Return a send-only `ProjectionActorRef` targeting this actor.
pub fn ProjectionActor::to_ref(self : ProjectionActor) -> ProjectionActorRef {
  {
    projection_name: self.projection_name,
    actor_ref: self.actor.to_ref(),
    stop_requested: self.stop_requested,
  }
}

///|
/// Return the current lifecycle snapshot of the underlying actor.
pub fn ProjectionActor::actor_status(
  self : ProjectionActor,
) -> @actors_rt.ActorStatus {
  self.actor.status()
}

///|
/// Wake the projection actor without blocking on a full mailbox.
pub fn ProjectionActor::wake(
  self : ProjectionActor,
) -> @actors_policy.Admission {
  self.to_ref().wake()
}

///|
/// Query the current `ProjectionStatus` snapshot under `timeout`.
pub async fn ProjectionActor::status(
  self : ProjectionActor,
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> ProjectionStatus {
  self.to_ref().status(timeout~)
}

///|
/// Request graceful stop and wait for the actor to cancel timers, finish any
/// in-flight batch, and reply.
pub async fn ProjectionActor::stop(
  self : ProjectionActor,
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> Unit {
  self.to_ref().stop(timeout~)
}

///|
/// Wait until the projection actor stops and return its final
/// `ProjectionStatus`.
pub async fn ProjectionActor::join(self : ProjectionActor) -> ProjectionStatus {
  self.actor.join()
}

///|
/// Cancel the projection actor and discard queued messages.
pub fn ProjectionActor::cancel(self : ProjectionActor) -> Unit {
  self.actor.cancel()
}

///|
/// Seal the mailbox, process remaining queued messages, and wait for exit.
pub async fn ProjectionActor::drain(self : ProjectionActor) -> Unit {
  self.actor.drain()
}
