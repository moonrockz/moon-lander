///|
/// Construction failures for checked pool parameters.
#derive(Eq, Debug)
pub(all) suberror WorkerConfigError {
  InvalidRestartCount(Int32)
  InvalidPoolSize(Int32)
  EmptyBackoffSchedule
  InvalidCallId(Int64)
}

///|
/// A point on the clock used by a supervisor, in milliseconds.
#derive(Eq, Debug)
pub struct WorkerTime {
  priv value : Int64
}

///|
/// A clock reading. Only differences between readings have meaning.
pub fn WorkerTime::WorkerTime(value : Int64) -> WorkerTime {
  { value, }
}

///|
/// The clock reading in milliseconds.
pub fn WorkerTime::to_int64(self : WorkerTime) -> Int64 {
  self.value
}

///|
/// Maximum worker pool size allowed by configuration.
pub let max_pool_size : Int32 = 64

///|
/// Validated worker pool size (`1..=64`, default `1`).
#derive(Eq, Hash, Compare, Debug)
pub struct PoolSize {
  priv value : Int32
}

///|
/// Constructs a validated `PoolSize` in `1..=64`.
pub fn PoolSize::PoolSize(value : Int32) -> PoolSize raise WorkerConfigError {
  if value < 1 || value > max_pool_size {
    raise InvalidPoolSize(value)
  }
  { value, }
}

///|
/// Default pool size of one worker.
pub fn PoolSize::default() -> PoolSize {
  { value: 1, }
}

///|
/// Returns the numeric pool size.
pub fn PoolSize::to_int(self : PoolSize) -> Int32 {
  self.value
}

///|
/// Positive identifier for one worker call (`>= 1`).
#derive(Eq, Hash, Compare, Debug)
pub struct CallId {
  priv value : Int64
}

///|
/// Constructs a validated `CallId` (`>= 1`).
pub fn CallId::CallId(value : Int64) -> CallId raise WorkerConfigError {
  if value < 1L {
    raise InvalidCallId(value)
  }
  { value, }
}

///|
/// First valid call identifier (`1`).
pub fn CallId::first() -> CallId {
  { value: 1L, }
}

///|
/// Advance the identifier, wrapping to one at the largest positive value.
pub fn CallId::next(self : CallId) -> CallId {
  if self.value == @int64.MAX_VALUE {
    CallId::first()
  } else {
    { value: self.value + 1L, }
  }
}

///|
/// Returns the numeric call identifier.
pub fn CallId::to_int64(self : CallId) -> Int64 {
  self.value
}

///|
/// Dispatch priority tier for queued worker calls.
#derive(Eq, Debug)
pub(all) enum CallPriority {
  /// Ahead of queued batch calls.
  Interactive
  /// In order after queued interactive calls.
  Batch
}

///|
/// Positive restart count bound for a sliding restart window.
#derive(Eq, Hash, Compare, Debug)
pub struct RestartCount {
  priv value : Int32
}

///|
/// Constructs a validated `RestartCount` (`>= 1`).
pub fn RestartCount::RestartCount(
  value : Int32,
) -> RestartCount raise WorkerConfigError {
  if value < 1 {
    raise InvalidRestartCount(value)
  }
  { value, }
}

///|
/// Returns the numeric restart count.
pub fn RestartCount::to_int(self : RestartCount) -> Int32 {
  self.value
}

///|
/// OTP-style restart policy for a supervised child worker.
#derive(Eq, Debug)
pub(all) enum RestartPolicy {
  /// Always restart on failure within the restart budget.
  Permanent
  /// Restart on abnormal exit or timeout within the restart budget; do not
  /// restart after clean idle retirement.
  Transient
  /// Never restart after failure; fail waiting calls immediately.
  Temporary
}

///|
/// Sliding-window restart budget with typed domain values and immutable
/// backoff schedule.
#derive(Eq, Debug)
pub struct RestartBudget {
  priv max_restarts : RestartCount
  priv window : @lander_core.TimeLimit
  priv backoff : ReadOnlyArray[@lander_core.TimeLimit]
}

///|
/// Constructs a validated `RestartBudget`. Rejects an empty backoff schedule.
pub fn RestartBudget::RestartBudget(
  max_restarts~ : RestartCount,
  window~ : @lander_core.TimeLimit,
  backoff~ : ReadOnlyArray[@lander_core.TimeLimit],
) -> RestartBudget raise WorkerConfigError {
  if backoff.is_empty() {
    raise EmptyBackoffSchedule
  }
  { max_restarts, window, backoff, }
}

///|
/// Default restart budget: 5 restarts in 60 seconds with 100 ms, 500 ms, and
/// 2000 ms backoff steps.
pub fn RestartBudget::default() -> RestartBudget {
  let window = @lander_core.TimeLimit::seconds(60) catch { _ => panic() }
  let b1 = @lander_core.TimeLimit::millis(100) catch { _ => panic() }
  let b2 = @lander_core.TimeLimit::millis(500) catch { _ => panic() }
  let b3 = @lander_core.TimeLimit::millis(2000) catch { _ => panic() }
  {
    max_restarts: { value: 5, },
    window,
    backoff: ReadOnlyArray::from_array([b1, b2, b3]),
  }
}

///|
/// Maximum restarts permitted inside one sliding window.
pub fn RestartBudget::max_restarts(self : RestartBudget) -> RestartCount {
  self.max_restarts
}

///|
/// Length of the sliding restart window.
pub fn RestartBudget::window(self : RestartBudget) -> @lander_core.TimeLimit {
  self.window
}

///|
/// Immutable backoff steps applied after consecutive failures.
pub fn RestartBudget::backoff(
  self : RestartBudget,
) -> ReadOnlyArray[@lander_core.TimeLimit] {
  self.backoff
}

///|
/// Backoff duration for failure number `failure_count` (`>= 1`, clamped to the
/// last configured backoff step).
pub fn RestartBudget::backoff_for(
  self : RestartBudget,
  failure_count : RestartCount,
) -> @lander_core.TimeLimit {
  let raw = failure_count.to_int()
  let idx = if raw - 1 >= self.backoff.length() {
    self.backoff.length() - 1
  } else {
    raw - 1
  }
  self.backoff[idx]
}

///|
/// Pure specification for one supervised worker slot.
#derive(Eq, Debug)
pub struct WorkerSpec {
  priv restart_policy : RestartPolicy
  priv restart_budget : RestartBudget
  priv call_timeout : @lander_core.TimeLimit
  priv idle_timeout : @lander_core.TimeLimit
  priv stop_grace : @lander_core.TimeLimit
  priv heartbeat : HeartbeatSpec?
}

///|
/// Constructs a `WorkerSpec` with explicit typed limits and policies.
pub fn WorkerSpec::WorkerSpec(
  restart_policy~ : RestartPolicy = Transient,
  restart_budget~ : RestartBudget = RestartBudget::default(),
  call_timeout? : @lander_core.TimeLimit,
  idle_timeout? : @lander_core.TimeLimit,
  stop_grace? : @lander_core.TimeLimit,
  heartbeat? : HeartbeatSpec,
) -> WorkerSpec {
  let default_call = @lander_core.TimeLimit::seconds(60) catch { _ => panic() }
  let default_idle = @lander_core.TimeLimit::seconds(300) catch { _ => panic() }
  let default_stop = @lander_core.TimeLimit::seconds(2) catch { _ => panic() }
  {
    restart_policy,
    restart_budget,
    call_timeout: call_timeout.unwrap_or(default_call),
    idle_timeout: idle_timeout.unwrap_or(default_idle),
    stop_grace: stop_grace.unwrap_or(default_stop),
    heartbeat,
  }
}

///|
/// Default worker specification (Transient, 60 s call timeout, 300 s idle
/// timeout, 2 s stop grace).
pub fn WorkerSpec::default() -> WorkerSpec {
  WorkerSpec()
}

///|
/// Restart policy applied when the worker crashes or times out.
pub fn WorkerSpec::restart_policy(self : WorkerSpec) -> RestartPolicy {
  self.restart_policy
}

///|
/// Sliding-window restart budget and backoff schedule.
pub fn WorkerSpec::restart_budget(self : WorkerSpec) -> RestartBudget {
  self.restart_budget
}

///|
/// Maximum duration allowed for one in-flight worker call.
pub fn WorkerSpec::call_timeout(self : WorkerSpec) -> @lander_core.TimeLimit {
  self.call_timeout
}

///|
/// Idle duration after which a quiet `Ready` worker is retired.
pub fn WorkerSpec::idle_timeout(self : WorkerSpec) -> @lander_core.TimeLimit {
  self.idle_timeout
}

///|
/// Grace period allowed for a worker to exit after stdin closes.
pub fn WorkerSpec::stop_grace(self : WorkerSpec) -> @lander_core.TimeLimit {
  self.stop_grace
}

///|
/// Optional liveness probe schedule (`None` by default for local child
/// processes).
pub fn WorkerSpec::heartbeat(self : WorkerSpec) -> HeartbeatSpec? {
  self.heartbeat
}

///|
pub extend RestartCount with Eq::{not_equal, equal}

///|
pub extend RestartCount with Compare::{compare}

///|
pub extend RestartCount with Hash::{hash, hash_combine}

///|
pub extend RestartCount with @debug.Debug::{to_repr}

///|
pub extend RestartPolicy with Eq::{not_equal, equal}

///|
pub extend RestartPolicy with @debug.Debug::{to_repr}

///|
pub extend RestartBudget with Eq::{not_equal, equal}

///|
pub extend RestartBudget with @debug.Debug::{to_repr}

///|
pub extend WorkerSpec with Eq::{not_equal, equal}

///|
pub extend WorkerSpec with @debug.Debug::{to_repr}

///|
pub extend WorkerConfigError with Eq::{not_equal, equal}

///|
pub extend WorkerConfigError with @debug.Debug::{to_repr}

///|
pub extend PoolSize with Eq::{not_equal, equal}

///|
pub extend PoolSize with Compare::{compare}

///|
pub extend PoolSize with Hash::{hash, hash_combine}

///|
pub extend PoolSize with @debug.Debug::{to_repr}

///|
pub extend CallId with Eq::{not_equal, equal}

///|
pub extend CallId with Compare::{compare}

///|
pub extend CallId with Hash::{hash, hash_combine}

///|
pub extend CallId with @debug.Debug::{to_repr}

///|
pub extend CallPriority with Eq::{not_equal, equal}

///|
pub extend CallPriority with @debug.Debug::{to_repr}
