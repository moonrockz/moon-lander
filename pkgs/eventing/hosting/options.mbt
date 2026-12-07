///|
/// Startup behavior for a hosted catch-up projection service.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum StartupMode {
  /// Launch the background catch-up worker immediately and return from the
  /// host start hook without waiting for an initial catch-up pass.
  Background
  /// Complete an initial `catch_up_all` pass during the start hook before
  /// invoking `started` and launching the background worker. Raises
  /// `ProjectionServiceError::StartupFailed` if the initial catch-up fails.
  CatchUpBeforeReady
}

///|
pub extend StartupMode with Eq::{equal, not_equal}

///|
pub extend StartupMode with Hash::{hash, hash_combine}

///|
pub extend StartupMode with @debug.Debug::{to_repr}

///|
/// Host action taken when a hosted projection worker hits a terminal failure.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum TerminalFailureMode {
  /// Request application shutdown with `@lander_hosting.ExitCode::failure()` and
  /// report `ProjectionServiceError::WorkerFailed` during stop.
  StopHost
  /// Stop only this projection worker and record its stopped status without
  /// stopping the host application.
  StopServiceOnly
}

///|
pub extend TerminalFailureMode with Eq::{equal, not_equal}

///|
pub extend TerminalFailureMode with Hash::{hash, hash_combine}

///|
pub extend TerminalFailureMode with @debug.Debug::{to_repr}

///|
/// Catch-up batch strategy used by a hosted projection worker on each pass.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CatchUpMode {
  /// Process at most one batch per pass via `CatchUpRunner::catch_up_once`.
  SingleBatch
  /// Drain available batches via `CatchUpRunner::catch_up_once` until a
  /// partial batch is observed or stop is requested.
  DrainAll
}

///|
pub extend CatchUpMode with Eq::{equal, not_equal}

///|
pub extend CatchUpMode with Hash::{hash, hash_combine}

///|
pub extend CatchUpMode with @debug.Debug::{to_repr}

///|
/// Policy controlling how a hosted projection worker reacts to
/// `@eventing.EventStoreError::CodecError`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CodecFailurePolicy {
  /// Stop the projection worker immediately without retrying codec errors.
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
/// Immutable configuration options for a hosted catch-up projection service.
#derive(Eq, @debug.Debug)
pub struct ProjectionServiceOptions {
  priv poll_interval : @lander_core.TimeLimit
  priv startup_mode : StartupMode
  priv catch_up_mode : CatchUpMode
  priv failure_policy : @eventing_bridge.FailurePolicy
  priv codec_failure_policy : CodecFailurePolicy
  priv terminal_failure_mode : TerminalFailureMode
}

///|
pub extend ProjectionServiceOptions with Eq::{equal, not_equal}

///|
pub extend ProjectionServiceOptions with @debug.Debug::{to_repr}

///|
/// Construct default `ProjectionServiceOptions`: 1 second poll interval,
/// `StartupMode::Background`, `CatchUpMode::DrainAll`,
/// `FailurePolicy::RetryForever(BackoffPolicy::default())`,
/// `CodecFailurePolicy::StopImmediately`, and `TerminalFailureMode::StopHost`.
pub fn ProjectionServiceOptions::default() -> ProjectionServiceOptions {
  let poll_interval = @lander_core.TimeLimit::seconds(1) catch {
    _ => abort("1 second is a valid time limit")
  }
  {
    poll_interval,
    startup_mode: StartupMode::Background,
    catch_up_mode: CatchUpMode::DrainAll,
    failure_policy: @eventing_bridge.FailurePolicy::RetryForever(
      @eventing_bridge.BackoffPolicy::default(),
    ),
    codec_failure_policy: CodecFailurePolicy::StopImmediately,
    terminal_failure_mode: TerminalFailureMode::StopHost,
  }
}

///|
/// Return the steady-state poll interval between catch-up passes.
pub fn ProjectionServiceOptions::poll_interval(
  self : ProjectionServiceOptions,
) -> @lander_core.TimeLimit {
  self.poll_interval
}

///|
/// Return the configured `StartupMode`.
pub fn ProjectionServiceOptions::startup_mode(
  self : ProjectionServiceOptions,
) -> StartupMode {
  self.startup_mode
}

///|
/// Return the configured `CatchUpMode`.
pub fn ProjectionServiceOptions::catch_up_mode(
  self : ProjectionServiceOptions,
) -> CatchUpMode {
  self.catch_up_mode
}

///|
/// Return the configured `@eventing_bridge.FailurePolicy`.
pub fn ProjectionServiceOptions::failure_policy(
  self : ProjectionServiceOptions,
) -> @eventing_bridge.FailurePolicy {
  self.failure_policy
}

///|
/// Return the configured `CodecFailurePolicy`.
pub fn ProjectionServiceOptions::codec_failure_policy(
  self : ProjectionServiceOptions,
) -> CodecFailurePolicy {
  self.codec_failure_policy
}

///|
/// Return the configured `TerminalFailureMode`.
pub fn ProjectionServiceOptions::terminal_failure_mode(
  self : ProjectionServiceOptions,
) -> TerminalFailureMode {
  self.terminal_failure_mode
}

///|
/// Return a new `ProjectionServiceOptions` with `poll_interval`, leaving
/// `self` unchanged.
pub fn ProjectionServiceOptions::with_poll_interval(
  self : ProjectionServiceOptions,
  poll_interval : @lander_core.TimeLimit,
) -> ProjectionServiceOptions {
  { ..self, poll_interval, }
}

///|
/// Return a new `ProjectionServiceOptions` with `startup_mode`, leaving `self`
/// unchanged.
pub fn ProjectionServiceOptions::with_startup_mode(
  self : ProjectionServiceOptions,
  startup_mode : StartupMode,
) -> ProjectionServiceOptions {
  { ..self, startup_mode, }
}

///|
/// Return a new `ProjectionServiceOptions` with `catch_up_mode`, leaving
/// `self` unchanged.
pub fn ProjectionServiceOptions::with_catch_up_mode(
  self : ProjectionServiceOptions,
  catch_up_mode : CatchUpMode,
) -> ProjectionServiceOptions {
  { ..self, catch_up_mode, }
}

///|
/// Return a new `ProjectionServiceOptions` with `failure_policy`, leaving
/// `self` unchanged.
pub fn ProjectionServiceOptions::with_failure_policy(
  self : ProjectionServiceOptions,
  failure_policy : @eventing_bridge.FailurePolicy,
) -> ProjectionServiceOptions {
  { ..self, failure_policy, }
}

///|
/// Return a new `ProjectionServiceOptions` with `codec_failure_policy`,
/// leaving `self` unchanged.
pub fn ProjectionServiceOptions::with_codec_failure_policy(
  self : ProjectionServiceOptions,
  codec_failure_policy : CodecFailurePolicy,
) -> ProjectionServiceOptions {
  { ..self, codec_failure_policy, }
}

///|
/// Return a new `ProjectionServiceOptions` with `terminal_failure_mode`,
/// leaving `self` unchanged.
pub fn ProjectionServiceOptions::with_terminal_failure_mode(
  self : ProjectionServiceOptions,
  terminal_failure_mode : TerminalFailureMode,
) -> ProjectionServiceOptions {
  { ..self, terminal_failure_mode, }
}

///|
/// Lifecycle state of a hosted catch-up projection worker.
#derive(Eq, @debug.Debug)
pub(all) enum ProjectionServiceState {
  /// The worker is active and polling or waiting for wake signals.
  Running
  /// The worker encountered store failures and is waiting for backoff attempt
  /// `attempt`.
  BackingOff(attempt~ : @eventing_bridge.AttemptCount)
  /// The worker stopped for `reason`.
  Stopped(reason~ : @eventing_bridge.ProjectionStopReason)
}

///|
pub extend ProjectionServiceState with Eq::{equal, not_equal}

///|
pub extend ProjectionServiceState with @debug.Debug::{to_repr}

///|
/// Immutable status snapshot reported by `RunningProjection::status`.
#derive(Eq, @debug.Debug)
pub struct ProjectionServiceStatus {
  priv service_name : @lander_hosting.ServiceName
  priv projection_name : @eventing.ProjectionName
  priv state : ProjectionServiceState
  priv last_position : @eventing.GlobalPosition?
  priv last_batch_events : @eventing_bridge.EventCount
  priv total_events_processed : @eventing_bridge.EventCount
  priv last_error : @eventing_bridge.EventStoreErrorKind?
}

///|
pub extend ProjectionServiceStatus with Eq::{equal, not_equal}

///|
pub extend ProjectionServiceStatus with @debug.Debug::{to_repr}

///|
fn ProjectionServiceStatus::initial(
  service_name : @lander_hosting.ServiceName,
  projection_name : @eventing.ProjectionName,
) -> ProjectionServiceStatus {
  {
    service_name,
    projection_name,
    state: ProjectionServiceState::Running,
    last_position: None,
    last_batch_events: @eventing_bridge.EventCount::zero(),
    total_events_processed: @eventing_bridge.EventCount::zero(),
    last_error: None,
  }
}

///|
/// Return the hosted `ServiceName` for this projection worker.
pub fn ProjectionServiceStatus::service_name(
  self : ProjectionServiceStatus,
) -> @lander_hosting.ServiceName {
  self.service_name
}

///|
/// Return the `ProjectionName` tracked by this status snapshot.
pub fn ProjectionServiceStatus::projection_name(
  self : ProjectionServiceStatus,
) -> @eventing.ProjectionName {
  self.projection_name
}

///|
/// Return the current lifecycle state of the worker.
pub fn ProjectionServiceStatus::state(
  self : ProjectionServiceStatus,
) -> ProjectionServiceState {
  self.state
}

///|
/// Return the last committed `GlobalPosition`, or `None` if no checkpoint has
/// been observed yet.
pub fn ProjectionServiceStatus::last_position(
  self : ProjectionServiceStatus,
) -> @eventing.GlobalPosition? {
  self.last_position
}

///|
/// Return the number of events processed in the most recent successful pass.
pub fn ProjectionServiceStatus::last_batch_events(
  self : ProjectionServiceStatus,
) -> @eventing_bridge.EventCount {
  self.last_batch_events
}

///|
/// Return the cumulative number of events processed by this worker
/// (saturating at `@int.MAX_VALUE`).
pub fn ProjectionServiceStatus::total_events_processed(
  self : ProjectionServiceStatus,
) -> @eventing_bridge.EventCount {
  self.total_events_processed
}

///|
/// Return the classification of the most recent store error, or `None` when
/// healthy.
pub fn ProjectionServiceStatus::last_error(
  self : ProjectionServiceStatus,
) -> @eventing_bridge.EventStoreErrorKind? {
  self.last_error
}

///|
/// Return the consecutive failure count while backing off, or `None` when not
/// backing off.
pub fn ProjectionServiceStatus::consecutive_failures(
  self : ProjectionServiceStatus,
) -> @eventing_bridge.AttemptCount? {
  match self.state {
    BackingOff(attempt~) => Some(attempt)
    Running | Stopped(_) => None
  }
}

///|
/// Failure raised by a hosted catch-up projection service during build,
/// startup catch-up, or terminal worker failure.
pub(all) suberror ProjectionServiceError {
  /// The caller-supplied runner factory raised `cause` during the start hook.
  BuildFailed(service~ : @lander_hosting.ServiceName, cause~ : Error)
  /// The initial `CatchUpBeforeReady` pass failed with `error`.
  StartupFailed(
    service~ : @lander_hosting.ServiceName,
    projection~ : @eventing.ProjectionName,
    error~ : @eventing.EventStoreError,
  )
  /// The background worker stopped due to a terminal `EventStoreError`.
  WorkerFailed(
    service~ : @lander_hosting.ServiceName,
    projection~ : @eventing.ProjectionName,
    error~ : @eventing.EventStoreError,
  )
}

///|
/// Return a human-readable description of `self` using only typed service and
/// projection names and safe store error formatting. Wrapped `cause` text and
/// unrestricted store error `reason` strings are omitted so untrusted strings
/// or secrets cannot leak.
pub fn ProjectionServiceError::message(self : ProjectionServiceError) -> String {
  match self {
    BuildFailed(service~, cause=_) =>
      "Projection service '\{service}' failed to build its catch-up runner"
    StartupFailed(service~, projection~, error~) =>
      "Projection service '\{service}' failed startup catch-up for projection '\{projection.as_string()}': \{@eventing_bridge.format_store_error(error)}"
    WorkerFailed(service~, projection~, error~) =>
      "Projection service '\{service}' stopped after terminal failure for projection '\{projection.as_string()}': \{@eventing_bridge.format_store_error(error)}"
  }
}

///|
pub impl Show for ProjectionServiceError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend ProjectionServiceError with Show::{output, to_string}
