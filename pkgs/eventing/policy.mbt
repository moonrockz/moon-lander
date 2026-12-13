///|
/// Error raised when parsing an `AttemptCount`.
#derive(Eq, @debug.Debug)
pub suberror AttemptCountError {
  /// The supplied attempt number is zero or negative.
  NonPositive(value~ : Int32)
}

///|
pub extend AttemptCountError with Eq::{equal, not_equal}

///|
pub extend AttemptCountError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self`.
pub fn AttemptCountError::message(self : AttemptCountError) -> String {
  let NonPositive(value~) = self
  "Invalid attempt count \{value}: attempt count must be at least 1"
}

///|
/// Positive attempt number (`>= 1`) for retry and backoff calculations.
#derive(Compare, Eq, Hash, @debug.Debug)
pub struct AttemptCount {
  priv value : Int32
}

///|
pub extend AttemptCount with Eq::{equal, not_equal}

///|
pub extend AttemptCount with Compare::{
  compare,
  lt as op_lt,
  le as op_le,
  ge as op_ge,
  gt as op_gt,
}

///|
pub extend AttemptCount with Hash::{hash, hash_combine}

///|
pub extend AttemptCount with @debug.Debug::{to_repr}

///|
/// Return the first attempt (`1`).
pub fn AttemptCount::first() -> AttemptCount {
  { value: 1, }
}

///|
/// Return the next attempt number, saturating at the largest `Int32`
/// (`@int.MAX_VALUE`) so the positive invariant never breaks.
pub fn AttemptCount::next(self : AttemptCount) -> AttemptCount {
  if self.value == @int.MAX_VALUE {
    self
  } else {
    { value: self.value + 1, }
  }
}

///|
/// Parse a positive integer (`>= 1`) into an `AttemptCount`.
pub fn AttemptCount::parse(
  value : Int32,
) -> AttemptCount raise AttemptCountError {
  guard value >= 1 else { raise NonPositive(value~) }
  { value, }
}

///|
/// Return the underlying positive attempt number.
pub fn AttemptCount::to_int(self : AttemptCount) -> Int32 {
  self.value
}

///|
pub impl Show for AttemptCount with fn output(self, logger) {
  logger.write_string(self.value.to_string())
}

///|
pub extend AttemptCount with Show::{to_string}

///|
/// Error raised when constructing a `BackoffPolicy`.
#derive(Eq, @debug.Debug)
pub suberror BackoffPolicyError {
  /// `max_delay` is smaller than `initial_delay`.
  MaxDelayBelowInitial(
    initial~ : @lander_core.TimeLimit,
    max~ : @lander_core.TimeLimit,
  )
  /// `multiplier` is zero or negative.
  NonPositiveMultiplier(value~ : Int32)
}

///|
pub extend BackoffPolicyError with Eq::{equal, not_equal}

///|
pub extend BackoffPolicyError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self`.
pub fn BackoffPolicyError::message(self : BackoffPolicyError) -> String {
  match self {
    MaxDelayBelowInitial(initial~, max~) =>
      "Invalid backoff policy: max_delay (\{max}) must not be below initial_delay (\{initial})"
    NonPositiveMultiplier(value~) =>
      "Invalid backoff policy: multiplier \{value} must be at least 1"
  }
}

///|
/// Immutable exponential or fixed retry backoff policy.
#derive(Eq, @debug.Debug)
pub struct BackoffPolicy {
  priv initial_delay : @lander_core.TimeLimit
  priv max_delay : @lander_core.TimeLimit
  priv multiplier : Int32
}

///|
pub extend BackoffPolicy with Eq::{equal, not_equal}

///|
pub extend BackoffPolicy with @debug.Debug::{to_repr}

///|
/// Construct a `BackoffPolicy` with validated bounds and a positive
/// `multiplier` (defaults to `2`).
pub fn BackoffPolicy::new(
  initial_delay~ : @lander_core.TimeLimit,
  max_delay~ : @lander_core.TimeLimit,
  multiplier~ : Int32 = 2,
) -> BackoffPolicy raise BackoffPolicyError {
  guard multiplier >= 1 else { raise NonPositiveMultiplier(value=multiplier) }
  guard max_delay >= initial_delay else {
    raise MaxDelayBelowInitial(initial=initial_delay, max=max_delay)
  }
  { initial_delay, max_delay, multiplier, }
}

///|
/// Construct a constant-delay `BackoffPolicy` where every attempt waits
/// `delay`. This constructor cannot fail.
pub fn BackoffPolicy::fixed(delay : @lander_core.TimeLimit) -> BackoffPolicy {
  { initial_delay: delay, max_delay: delay, multiplier: 1, }
}

///|
/// Construct the default exponential backoff policy (100 ms initial delay,
/// 30 s maximum delay, multiplier 2).
pub fn BackoffPolicy::default() -> BackoffPolicy {
  let initial_delay = @lander_core.TimeLimit::millis(100) catch {
    _ => abort("100 ms is a valid time limit")
  }
  let max_delay = @lander_core.TimeLimit::seconds(30) catch {
    _ => abort("30 seconds is a valid time limit")
  }
  { initial_delay, max_delay, multiplier: 2, }
}

///|
/// Return the initial retry delay.
pub fn BackoffPolicy::initial_delay(
  self : BackoffPolicy,
) -> @lander_core.TimeLimit {
  self.initial_delay
}

///|
/// Return the maximum retry delay cap.
pub fn BackoffPolicy::max_delay(self : BackoffPolicy) -> @lander_core.TimeLimit {
  self.max_delay
}

///|
/// Return the positive backoff multiplier.
pub fn BackoffPolicy::multiplier(self : BackoffPolicy) -> Int32 {
  self.multiplier
}

///|
/// Compute the retry delay for `attempt` using overflow-safe 64-bit
/// saturating multiplication capped at `max_delay`.
pub fn BackoffPolicy::delay_for_attempt(
  self : BackoffPolicy,
  attempt : AttemptCount,
) -> @lander_core.TimeLimit {
  let count = attempt.to_int()
  if count <= 1 || self.multiplier == 1 || self.initial_delay == self.max_delay {
    return self.initial_delay
  }
  let cap = self.max_delay.to_millis().to_int64()
  let factor = self.multiplier.to_int64()
  let mut current = self.initial_delay.to_millis().to_int64()
  let limit_before_mul = cap / factor
  let mut step = 1
  while step < count {
    if current > limit_before_mul {
      return self.max_delay
    }
    current = current * factor
    if current >= cap {
      return self.max_delay
    }
    step += 1
  }
  @lander_core.TimeLimit::millis(current.to_int()) catch {
    _ => self.max_delay
  }
}

///|
/// Error raised when parsing a `FailureLimit`.
#derive(Eq, @debug.Debug)
pub suberror FailureLimitError {
  /// The supplied failure limit is zero or negative.
  NonPositive(value~ : Int32)
}

///|
pub extend FailureLimitError with Eq::{equal, not_equal}

///|
pub extend FailureLimitError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self`.
pub fn FailureLimitError::message(self : FailureLimitError) -> String {
  let NonPositive(value~) = self
  "Invalid failure limit \{value}: failure limit must be at least 1"
}

///|
/// Positive maximum number of consecutive failures before stopping (`>= 1`).
#derive(Compare, Eq, Hash, @debug.Debug)
pub struct FailureLimit {
  priv value : Int32
}

///|
pub extend FailureLimit with Eq::{equal, not_equal}

///|
pub extend FailureLimit with Compare::{
  compare,
  lt as op_lt,
  le as op_le,
  ge as op_ge,
  gt as op_gt,
}

///|
pub extend FailureLimit with Hash::{hash, hash_combine}

///|
pub extend FailureLimit with @debug.Debug::{to_repr}

///|
/// Parse a positive integer (`>= 1`) into a `FailureLimit`.
pub fn FailureLimit::parse(
  value : Int32,
) -> FailureLimit raise FailureLimitError {
  guard value >= 1 else { raise NonPositive(value~) }
  { value, }
}

///|
/// Return the underlying positive failure limit.
pub fn FailureLimit::to_int(self : FailureLimit) -> Int32 {
  self.value
}

///|
pub impl Show for FailureLimit with fn output(self, logger) {
  logger.write_string(self.value.to_string())
}

///|
pub extend FailureLimit with Show::{to_string}

///|
/// Policy that governs whether consecutive failures retry with backoff or stop.
#derive(Eq, @debug.Debug)
pub(all) enum FailurePolicy {
  /// Retry every failure with the delay computed from the supplied backoff policy.
  RetryForever(BackoffPolicy)
  /// Stop once `consecutive_failures` reaches `max_failures`; otherwise retry
  /// with `backoff`.
  StopAfter(max_failures~ : FailureLimit, backoff~ : BackoffPolicy)
}

///|
pub extend FailurePolicy with Eq::{equal, not_equal}

///|
pub extend FailurePolicy with @debug.Debug::{to_repr}

///|
/// Pure decision returned by `FailurePolicy::decide`.
#derive(Eq, @debug.Debug)
pub(all) enum FailureDecision {
  /// Retry after waiting `delay`.
  Retry(delay~ : @lander_core.TimeLimit)
  /// Stop processing because the failure limit was reached.
  Stop
}

///|
pub extend FailureDecision with Eq::{equal, not_equal}

///|
pub extend FailureDecision with @debug.Debug::{to_repr}

///|
/// Evaluate `self` for `consecutive_failures` and return whether to retry with
/// a delay or stop.
pub fn FailurePolicy::decide(
  self : FailurePolicy,
  consecutive_failures~ : AttemptCount,
) -> FailureDecision {
  match self {
    RetryForever(backoff) =>
      Retry(delay=backoff.delay_for_attempt(consecutive_failures))
    StopAfter(max_failures~, backoff~) =>
      if consecutive_failures.to_int() >= max_failures.to_int() {
        Stop
      } else {
        Retry(delay=backoff.delay_for_attempt(consecutive_failures))
      }
  }
}
