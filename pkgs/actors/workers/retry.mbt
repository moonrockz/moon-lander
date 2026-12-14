///|
/// Errors raised when constructing a checked `RetryBudget`.
#derive(Eq, Debug)
pub(all) suberror RetryError {
  /// `max_retries` must be at least 1.
  NonPositiveMaxRetries(Int32)
  /// The backoff delay schedule must contain at least one duration.
  EmptyRetryBackoff
}

///|
/// Checked retry count and backoff schedule for explicitly opt-in idempotent
/// calls.
#derive(Eq, Debug)
pub struct RetryBudget {
  priv max_retries : Int32
  priv backoff : ReadOnlyArray[@lander_core.TimeLimit]
}

///|
/// Construct a validated `RetryBudget` with positive `max_retries` and a
/// non-empty backoff delay list.
pub fn RetryBudget::RetryBudget(
  max_retries~ : Int32,
  backoff~ : ReadOnlyArray[@lander_core.TimeLimit],
) -> RetryBudget raise RetryError {
  guard max_retries > 0 else { raise NonPositiveMaxRetries(max_retries) }
  guard !backoff.is_empty() else { raise EmptyRetryBackoff }
  { max_retries, backoff, }
}

///|
/// Maximum number of retry attempts after the initial attempt fails.
pub fn RetryBudget::max_retries(self : RetryBudget) -> Int32 {
  self.max_retries
}

///|
/// Backoff schedule between retry attempts.
pub fn RetryBudget::backoff(
  self : RetryBudget,
) -> ReadOnlyArray[@lander_core.TimeLimit] {
  self.backoff
}

///|
/// Backoff delay for zero-based retry index `retry_index`, clamped to the last
/// entry of the schedule.
pub fn RetryBudget::delay_for(
  self : RetryBudget,
  retry_index : Int32,
) -> @lander_core.TimeLimit {
  let idx = if retry_index < 0 {
    0
  } else if retry_index >= self.backoff.length() {
    self.backoff.length() - 1
  } else {
    retry_index
  }
  self.backoff[idx]
}

///|
/// Retry policy for a pool call. `NoRetry` is always the default so
/// non-idempotent work is never replayed automatically.
pub(all) enum RetryPolicy {
  /// Never replay a failed call (default).
  NoRetry
  /// Explicitly opt in to retrying an idempotent call within `RetryBudget`
  /// when the classifier predicate returns `true` for the `WorkerPoolError`.
  Idempotent(RetryBudget, (WorkerPoolError) -> Bool)
}
