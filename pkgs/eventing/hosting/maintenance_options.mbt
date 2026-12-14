///|
/// Failure raised when constructing checked maintenance job configuration.
#derive(Eq, @debug.Debug)
pub suberror MaintenanceConfigError {
  /// The requested work budget was zero or negative.
  NonPositiveWorkBudget(value~ : Int32)
}

///|
pub extend MaintenanceConfigError with Eq::{equal, not_equal}

///|
pub extend MaintenanceConfigError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self`.
pub fn MaintenanceConfigError::message(self : MaintenanceConfigError) -> String {
  match self {
    NonPositiveWorkBudget(value~) =>
      "WorkBudget must be at least 1, got \{value}"
  }
}

///|
pub impl Show for MaintenanceConfigError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend MaintenanceConfigError with Show::{output, to_string}

///|
/// Checked positive work limit (`>= 1`) bounding the number of records or
/// items a single maintenance pass may process.
#derive(Compare, Eq, Hash, @debug.Debug)
pub struct WorkBudget {
  priv value : Int32
}

///|
pub extend WorkBudget with Compare::{compare, lt, le, gt, ge}

///|
pub extend WorkBudget with Eq::{equal, not_equal}

///|
pub extend WorkBudget with Hash::{hash, hash_combine}

///|
pub extend WorkBudget with @debug.Debug::{to_repr}

///|
pub impl Show for WorkBudget with fn output(self, logger) {
  logger.write_string(self.value.to_string())
}

///|
pub extend WorkBudget with Show::{output, to_string}

///|
/// Parse a positive work budget (`>= 1`). Rejects zero and negative values
/// before a maintenance job starts.
pub fn WorkBudget::parse(
  value : Int32,
) -> WorkBudget raise MaintenanceConfigError {
  guard value >= 1 else { raise NonPositiveWorkBudget(value~) }
  { value, }
}

///|
/// Return the default `WorkBudget` (64).
pub fn WorkBudget::default() -> WorkBudget {
  { value: 64, }
}

///|
/// Return the integer value of `self`.
pub fn WorkBudget::to_int(self : WorkBudget) -> Int32 {
  self.value
}

///|
/// Scheduling mode controlling whether a maintenance worker runs one bounded
/// pass per wake/tick or continues bounded passes while `Pending` is returned.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum MaintenanceScheduleMode {
  /// Run at most one bounded pass per poll interval or coalesced wake.
  SinglePass
  /// Continue running bounded passes while the job reports `Pending`, checking
  /// for stop between passes, until `CaughtUp`, `Failed`, or `RebuildRequired`.
  DrainPending
}

///|
pub extend MaintenanceScheduleMode with Eq::{equal, not_equal}

///|
pub extend MaintenanceScheduleMode with Hash::{hash, hash_combine}

///|
pub extend MaintenanceScheduleMode with @debug.Debug::{to_repr}

///|
/// Immutable configuration options for a hosted maintenance job.
#derive(Eq, @debug.Debug)
pub struct MaintenanceJobOptions {
  priv poll_interval : @lander_core.TimeLimit
  priv work_budget : WorkBudget
  priv schedule_mode : MaintenanceScheduleMode
  priv failure_policy : @eventing_bridge.FailurePolicy
  priv terminal_failure_mode : TerminalFailureMode
  priv run_on_start : Bool
}

///|
pub extend MaintenanceJobOptions with Eq::{equal, not_equal}

///|
pub extend MaintenanceJobOptions with @debug.Debug::{to_repr}

///|
/// Construct default `MaintenanceJobOptions`: 1 second poll interval,
/// `WorkBudget::default()` (64), `MaintenanceScheduleMode::DrainPending`,
/// `FailurePolicy::RetryForever(BackoffPolicy::default())`,
/// `TerminalFailureMode::StopHost`, and `run_on_start = true`.
pub fn MaintenanceJobOptions::default() -> MaintenanceJobOptions {
  let poll_interval = @lander_core.TimeLimit::seconds(1) catch {
    _ => abort("1 second is a valid time limit")
  }
  {
    poll_interval,
    work_budget: WorkBudget::default(),
    schedule_mode: MaintenanceScheduleMode::DrainPending,
    failure_policy: @eventing_bridge.FailurePolicy::RetryForever(
      @eventing_bridge.BackoffPolicy::default(),
    ),
    terminal_failure_mode: TerminalFailureMode::StopHost,
    run_on_start: true,
  }
}

///|
/// Return the steady-state poll interval between maintenance passes.
pub fn MaintenanceJobOptions::poll_interval(
  self : MaintenanceJobOptions,
) -> @lander_core.TimeLimit {
  self.poll_interval
}

///|
/// Return the checked positive `WorkBudget` for each pass.
pub fn MaintenanceJobOptions::work_budget(
  self : MaintenanceJobOptions,
) -> WorkBudget {
  self.work_budget
}

///|
/// Return the configured `MaintenanceScheduleMode`.
pub fn MaintenanceJobOptions::schedule_mode(
  self : MaintenanceJobOptions,
) -> MaintenanceScheduleMode {
  self.schedule_mode
}

///|
/// Return the configured `@eventing_bridge.FailurePolicy`.
pub fn MaintenanceJobOptions::failure_policy(
  self : MaintenanceJobOptions,
) -> @eventing_bridge.FailurePolicy {
  self.failure_policy
}

///|
/// Return the configured `TerminalFailureMode`.
pub fn MaintenanceJobOptions::terminal_failure_mode(
  self : MaintenanceJobOptions,
) -> TerminalFailureMode {
  self.terminal_failure_mode
}

///|
/// Return whether the job runs an initial pass immediately upon start.
pub fn MaintenanceJobOptions::run_on_start(
  self : MaintenanceJobOptions,
) -> Bool {
  self.run_on_start
}

///|
/// Return a new `MaintenanceJobOptions` with `poll_interval`, leaving `self`
/// unchanged.
pub fn MaintenanceJobOptions::with_poll_interval(
  self : MaintenanceJobOptions,
  poll_interval : @lander_core.TimeLimit,
) -> MaintenanceJobOptions {
  { ..self, poll_interval, }
}

///|
/// Return a new `MaintenanceJobOptions` with `work_budget`, leaving `self`
/// unchanged.
pub fn MaintenanceJobOptions::with_work_budget(
  self : MaintenanceJobOptions,
  work_budget : WorkBudget,
) -> MaintenanceJobOptions {
  { ..self, work_budget, }
}

///|
/// Return a new `MaintenanceJobOptions` with `schedule_mode`, leaving `self`
/// unchanged.
pub fn MaintenanceJobOptions::with_schedule_mode(
  self : MaintenanceJobOptions,
  schedule_mode : MaintenanceScheduleMode,
) -> MaintenanceJobOptions {
  { ..self, schedule_mode, }
}

///|
/// Return a new `MaintenanceJobOptions` with `failure_policy`, leaving `self`
/// unchanged.
pub fn MaintenanceJobOptions::with_failure_policy(
  self : MaintenanceJobOptions,
  failure_policy : @eventing_bridge.FailurePolicy,
) -> MaintenanceJobOptions {
  { ..self, failure_policy, }
}

///|
/// Return a new `MaintenanceJobOptions` with `terminal_failure_mode`, leaving
/// `self` unchanged.
pub fn MaintenanceJobOptions::with_terminal_failure_mode(
  self : MaintenanceJobOptions,
  terminal_failure_mode : TerminalFailureMode,
) -> MaintenanceJobOptions {
  { ..self, terminal_failure_mode, }
}

///|
/// Return a new `MaintenanceJobOptions` with `run_on_start`, leaving `self`
/// unchanged.
pub fn MaintenanceJobOptions::with_run_on_start(
  self : MaintenanceJobOptions,
  run_on_start : Bool,
) -> MaintenanceJobOptions {
  { ..self, run_on_start, }
}

///|
/// Explicit immutable inputs passed to one bounded maintenance pass.
#derive(Eq, @debug.Debug)
pub struct MaintenancePassContext[P] {
  priv now : @eventing.Timestamp
  priv budget : WorkBudget
  priv cursor : P?
}

///|
/// Construct a `MaintenancePassContext` with explicit clock reading `now`,
/// positive `budget`, and last committed durable `cursor`.
pub fn[P] MaintenancePassContext::new(
  now~ : @eventing.Timestamp,
  budget~ : WorkBudget,
  cursor~ : P?,
) -> MaintenancePassContext[P] {
  { now, budget, cursor, }
}

///|
/// Return the timestamp read from the job's explicit clock when the pass began.
pub fn[P] MaintenancePassContext::now(
  self : MaintenancePassContext[P],
) -> @eventing.Timestamp {
  self.now
}

///|
/// Return the positive `WorkBudget` bounding this pass.
pub fn[P] MaintenancePassContext::budget(
  self : MaintenancePassContext[P],
) -> WorkBudget {
  self.budget
}

///|
/// Return the last durably committed source cursor, or `None` before any
/// progress has been committed.
pub fn[P] MaintenancePassContext::cursor(
  self : MaintenancePassContext[P],
) -> P? {
  self.cursor
}

///|
/// Outcome of one bounded maintenance pass parameterized by source cursor `P`.
#derive(Eq, @debug.Debug)
pub(all) enum MaintenancePassResult[P] {
  /// The pass reached the end of currently available work and committed
  /// `cursor` (when `Some`).
  CaughtUp(cursor~ : P?, processed~ : @eventing_bridge.EventCount)
  /// The pass committed `cursor` (when `Some`) and more work remains pending.
  Pending(cursor~ : P?, processed~ : @eventing_bridge.EventCount)
  /// The pass failed without advancing durable progress; `reason` is an
  /// application-supplied diagnostic string.
  Failed(reason~ : String)
  /// The source detected divergence against the saved prefix/cursor. The job
  /// retains the prior committed cursor, stops scheduling further passes, and
  /// requires a rebuild. `reason` is an application-supplied diagnostic string.
  RebuildRequired(reason~ : String)
}

///|
/// Why a hosted maintenance job stopped.
#derive(Eq, @debug.Debug)
pub(all) enum MaintenanceStopReason {
  /// Stopped cleanly via `stop()`.
  GracefulStop
  /// Stopped after exhausting the configured `FailurePolicy`.
  Failed(reason~ : String)
  /// Stopped because the source reported prefix/cursor divergence.
  RebuildRequired(reason~ : String)
  /// Stopped because the owning scope or shutdown timeout cancelled the worker.
  Cancelled
}

///|
pub extend MaintenanceStopReason with Eq::{equal, not_equal}

///|
pub extend MaintenanceStopReason with @debug.Debug::{to_repr}

///|
/// Lifecycle state of a hosted maintenance job.
#derive(Eq, @debug.Debug)
pub(all) enum MaintenanceJobState {
  /// The job is active and running passes or waiting for schedule/wake signals.
  Running
  /// The job encountered failures and is backing off on `attempt`.
  BackingOff(attempt~ : @eventing_bridge.AttemptCount)
  /// The job halted because the source requires a rebuild before advancing.
  RebuildRequired(reason~ : String)
  /// The job stopped for `reason`.
  Stopped(reason~ : MaintenanceStopReason)
}

///|
pub extend MaintenanceJobState with Eq::{equal, not_equal}

///|
pub extend MaintenanceJobState with @debug.Debug::{to_repr}

///|
/// Immutable status snapshot reported by `RunningMaintenanceJob::status`.
#derive(Eq, @debug.Debug)
pub struct MaintenanceJobStatus[P] {
  priv service_name : @lander_hosting.ServiceName
  priv state : MaintenanceJobState
  priv last_cursor : P?
  priv last_pass_processed : @eventing_bridge.EventCount
  priv total_processed : @eventing_bridge.EventCount
  priv completed_passes : @eventing_bridge.EventCount
  priv last_error : String?
}

///|
fn[P] MaintenanceJobStatus::initial(
  service_name : @lander_hosting.ServiceName,
  initial_cursor : P?,
) -> MaintenanceJobStatus[P] {
  {
    service_name,
    state: MaintenanceJobState::Running,
    last_cursor: initial_cursor,
    last_pass_processed: @eventing_bridge.EventCount::zero(),
    total_processed: @eventing_bridge.EventCount::zero(),
    completed_passes: @eventing_bridge.EventCount::zero(),
    last_error: None,
  }
}

///|
/// Return the hosted `ServiceName` of this maintenance job.
pub fn[P] MaintenanceJobStatus::service_name(
  self : MaintenanceJobStatus[P],
) -> @lander_hosting.ServiceName {
  self.service_name
}

///|
/// Return the current `MaintenanceJobState`.
pub fn[P] MaintenanceJobStatus::state(
  self : MaintenanceJobStatus[P],
) -> MaintenanceJobState {
  self.state
}

///|
/// Return the last durably committed source cursor, or `None` if no progress
/// has been committed yet.
pub fn[P] MaintenanceJobStatus::last_cursor(
  self : MaintenanceJobStatus[P],
) -> P? {
  self.last_cursor
}

///|
/// Return the number of items processed during the most recent successful pass.
pub fn[P] MaintenanceJobStatus::last_pass_processed(
  self : MaintenanceJobStatus[P],
) -> @eventing_bridge.EventCount {
  self.last_pass_processed
}

///|
/// Return the cumulative number of items processed across all successful passes
/// (saturating at `@int.MAX_VALUE`).
pub fn[P] MaintenanceJobStatus::total_processed(
  self : MaintenanceJobStatus[P],
) -> @eventing_bridge.EventCount {
  self.total_processed
}

///|
/// Return the number of completed passes (saturating at `@int.MAX_VALUE`).
pub fn[P] MaintenanceJobStatus::completed_passes(
  self : MaintenanceJobStatus[P],
) -> @eventing_bridge.EventCount {
  self.completed_passes
}

///|
/// Return the diagnostic reason of the most recent failure or rebuild notice,
/// if any.
pub fn[P] MaintenanceJobStatus::last_error(
  self : MaintenanceJobStatus[P],
) -> String? {
  self.last_error
}

///|
/// Return the consecutive failure count while backing off, or `None` otherwise.
pub fn[P] MaintenanceJobStatus::consecutive_failures(
  self : MaintenanceJobStatus[P],
) -> @eventing_bridge.AttemptCount? {
  match self.state {
    BackingOff(attempt~) => Some(attempt)
    Running | RebuildRequired(..) | Stopped(..) => None
  }
}

///|
/// Failure raised by a hosted maintenance or archive service during build or
/// terminal stop.
pub(all) suberror MaintenanceServiceError {
  /// The caller-supplied job factory raised `cause` during the start hook.
  BuildFailed(service~ : @lander_hosting.ServiceName, cause~ : Error)
  /// The maintenance worker stopped after exhausting its failure policy.
  WorkerFailed(service~ : @lander_hosting.ServiceName, reason~ : String)
  /// The maintenance worker halted because the source reported divergence.
  RebuildRequired(service~ : @lander_hosting.ServiceName, reason~ : String)
}

///|
/// Return a human-readable description of `self` using only typed service names
/// so untrusted `cause` or `reason` strings cannot leak into logs.
pub fn MaintenanceServiceError::message(
  self : MaintenanceServiceError,
) -> String {
  match self {
    BuildFailed(service~, cause=_) =>
      "Maintenance service '\{service}' failed to build its job"
    WorkerFailed(service~, reason=_) =>
      "Maintenance service '\{service}' stopped after terminal failure"
    RebuildRequired(service~, reason=_) =>
      "Maintenance service '\{service}' stopped because a rebuild is required"
  }
}

///|
pub impl Show for MaintenanceServiceError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend MaintenanceServiceError with Show::{output, to_string}
