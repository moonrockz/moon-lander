///|
/// Failure raised when constructing a checked entity manager capacity limit.
#derive(Eq, @debug.Debug)
pub suberror EntityLimitError {
  /// The per-stream pending queue limit was zero or negative.
  NonPositivePendingLimit(value~ : Int32)
  /// The cross-manager concurrent activation limit was zero or negative.
  NonPositiveConcurrentStarts(value~ : Int32)
}

///|
pub extend EntityLimitError with Eq::{equal, not_equal}

///|
pub extend EntityLimitError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self`.
pub fn EntityLimitError::message(self : EntityLimitError) -> String {
  match self {
    NonPositivePendingLimit(value~) =>
      "MaxPendingPerStream must be at least 1, got \{value}"
    NonPositiveConcurrentStarts(value~) =>
      "MaxConcurrentStarts must be at least 1, got \{value}"
  }
}

///|
pub impl Show for EntityLimitError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend EntityLimitError with Show::{output, to_string}

///|
/// Checked positive bound on pending callers queued for a single stream inside
/// an `EntityManager`.
#derive(Compare, Eq, Hash, @debug.Debug)
pub struct MaxPendingPerStream {
  priv value : Int32
}

///|
pub extend MaxPendingPerStream with Compare::{compare, lt, le, gt, ge}

///|
pub extend MaxPendingPerStream with Eq::{equal, not_equal}

///|
pub extend MaxPendingPerStream with Hash::{hash, hash_combine}

///|
pub extend MaxPendingPerStream with @debug.Debug::{to_repr}

///|
pub impl Show for MaxPendingPerStream with fn output(self, logger) {
  logger.write_string(self.value.to_string())
}

///|
pub extend MaxPendingPerStream with Show::{output, to_string}

///|
/// Parse a positive per-stream pending queue limit (`>= 1`).
pub fn MaxPendingPerStream::parse(
  value : Int32,
) -> MaxPendingPerStream raise EntityLimitError {
  guard value >= 1 else { raise NonPositivePendingLimit(value~) }
  { value, }
}

///|
/// Return the default per-stream pending limit (64).
pub fn MaxPendingPerStream::default() -> MaxPendingPerStream {
  { value: 64, }
}

///|
/// Return the integer value of `self`.
pub fn MaxPendingPerStream::to_int(self : MaxPendingPerStream) -> Int32 {
  self.value
}

///|
/// Checked positive bound on concurrent stream activations across an
/// `EntityManager`.
#derive(Compare, Eq, Hash, @debug.Debug)
pub struct MaxConcurrentStarts {
  priv value : Int32
}

///|
pub extend MaxConcurrentStarts with Compare::{compare, lt, le, gt, ge}

///|
pub extend MaxConcurrentStarts with Eq::{equal, not_equal}

///|
pub extend MaxConcurrentStarts with Hash::{hash, hash_combine}

///|
pub extend MaxConcurrentStarts with @debug.Debug::{to_repr}

///|
pub impl Show for MaxConcurrentStarts with fn output(self, logger) {
  logger.write_string(self.value.to_string())
}

///|
pub extend MaxConcurrentStarts with Show::{output, to_string}

///|
/// Parse a positive cross-manager concurrent activation limit (`>= 1`).
pub fn MaxConcurrentStarts::parse(
  value : Int32,
) -> MaxConcurrentStarts raise EntityLimitError {
  guard value >= 1 else { raise NonPositiveConcurrentStarts(value~) }
  { value, }
}

///|
/// Return the default concurrent activation limit (16).
pub fn MaxConcurrentStarts::default() -> MaxConcurrentStarts {
  { value: 16, }
}

///|
/// Return the integer value of `self`.
pub fn MaxConcurrentStarts::to_int(self : MaxConcurrentStarts) -> Int32 {
  self.value
}

///|
/// Idle retirement policy for activated entities in an `EntityManager`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum IdlePolicy {
  /// Keep activated entities alive until terminal completion or manager
  /// shutdown.
  KeepAlive
  /// Retire an entity after `TimeLimit` elapses with no pending or in-flight
  /// operations.
  RetireAfter(@lander_core.TimeLimit)
}

///|
pub extend IdlePolicy with Eq::{equal, not_equal}

///|
pub extend IdlePolicy with Hash::{hash, hash_combine}

///|
pub extend IdlePolicy with @debug.Debug::{to_repr}

///|
/// Return the default `IdlePolicy` (`KeepAlive`).
pub fn IdlePolicy::default() -> IdlePolicy {
  IdlePolicy::KeepAlive
}

///|
/// Classification of which capacity bound rejected a call to `EntityManager`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum EntityCapacityKind {
  /// The target stream reached its `MaxPendingPerStream` bound.
  PendingQueueFull(limit~ : MaxPendingPerStream)
  /// The manager reached its `MaxConcurrentStarts` bound for cold streams.
  ConcurrentStartsFull(limit~ : MaxConcurrentStarts)
}

///|
pub extend EntityCapacityKind with Eq::{equal, not_equal}

///|
pub extend EntityCapacityKind with Hash::{hash, hash_combine}

///|
pub extend EntityCapacityKind with @debug.Debug::{to_repr}

///|
/// Failure raised by an `EntityManager` operation.
#derive(@debug.Debug)
pub suberror EntityManagerError {
  /// A configured capacity bound rejected the call without creating new work.
  CapacityReached(stream_id~ : @eventing.StreamId, kind~ : EntityCapacityKind)
  /// The single end-to-end wait limit expired before the operation completed.
  TimedOut(stream_id~ : @eventing.StreamId, limit~ : @lander_core.TimeLimit)
  /// The event or snapshot store returned a recoverable error during startup
  /// or command execution.
  StoreError(
    stream_id~ : @eventing.StreamId,
    error~ : @eventing.EventStoreError,
  )
  /// The manager is stopping or stopped and no longer accepts or starts work.
  Stopped(stream_id~ : @eventing.StreamId)
  /// The underlying entity actor or its cleanup failed.
  ActorFailed(stream_id~ : @eventing.StreamId, error~ : Error)
}

///|
pub extend EntityManagerError with @debug.Debug::{to_repr}

///|
/// Return a human-readable description of `self` without leaking raw error
/// payloads.
pub fn EntityManagerError::message(self : EntityManagerError) -> String {
  match self {
    CapacityReached(stream_id~, kind=PendingQueueFull(limit~)) =>
      "Entity stream '\{stream_id.as_string()}' reached pending limit \{limit}"
    CapacityReached(stream_id~, kind=ConcurrentStartsFull(limit~)) =>
      "Entity manager reached concurrent activation limit \{limit} for stream '\{stream_id.as_string()}'"
    TimedOut(stream_id~, limit~) =>
      "Entity operation on stream '\{stream_id.as_string()}' timed out after \{limit.to_millis()}ms"
    StoreError(stream_id~, error~) =>
      "Entity operation on stream '\{stream_id.as_string()}' failed: \{@eventing_bridge.format_store_error(error)}"
    Stopped(stream_id~) =>
      "Entity manager stopped before completing operation for stream '\{stream_id.as_string()}'"
    ActorFailed(stream_id~, error=_) =>
      "Entity actor for stream '\{stream_id.as_string()}' failed"
  }
}

///|
pub impl Show for EntityManagerError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend EntityManagerError with Show::{output, to_string}

///|
fn default_entity_cleanup_limit() -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::seconds(5) catch {
    _ => abort("5 seconds is a valid time limit")
  }
}

///|
/// Immutable configuration options for an `EntityManager`.
#derive(Eq, @debug.Debug)
pub struct EntityManagerOptions {
  priv max_pending_per_stream : MaxPendingPerStream
  priv max_concurrent_starts : MaxConcurrentStarts
  priv idle_policy : IdlePolicy
  priv mailbox : @actors_policy.MailboxPolicy
  priv cleanup_limit : @lander_core.TimeLimit
}

///|
pub extend EntityManagerOptions with Eq::{equal, not_equal}

///|
pub extend EntityManagerOptions with @debug.Debug::{to_repr}

///|
/// Construct default `EntityManagerOptions`: 64 pending calls per stream, 16
/// concurrent starts across the manager, `IdlePolicy::KeepAlive`, default
/// actor mailbox policy, and a 5-second cleanup limit.
pub fn EntityManagerOptions::default() -> EntityManagerOptions {
  {
    max_pending_per_stream: MaxPendingPerStream::default(),
    max_concurrent_starts: MaxConcurrentStarts::default(),
    idle_policy: IdlePolicy::default(),
    mailbox: @actors_policy.MailboxPolicy::default(),
    cleanup_limit: default_entity_cleanup_limit(),
  }
}

///|
/// Return the configured `MaxPendingPerStream` bound.
pub fn EntityManagerOptions::max_pending_per_stream(
  self : EntityManagerOptions,
) -> MaxPendingPerStream {
  self.max_pending_per_stream
}

///|
/// Return the configured `MaxConcurrentStarts` bound.
pub fn EntityManagerOptions::max_concurrent_starts(
  self : EntityManagerOptions,
) -> MaxConcurrentStarts {
  self.max_concurrent_starts
}

///|
/// Return the configured `IdlePolicy`.
pub fn EntityManagerOptions::idle_policy(
  self : EntityManagerOptions,
) -> IdlePolicy {
  self.idle_policy
}

///|
/// Return the configured actor `MailboxPolicy` for spawned entity actors.
pub fn EntityManagerOptions::mailbox(
  self : EntityManagerOptions,
) -> @actors_policy.MailboxPolicy {
  self.mailbox
}

///|
/// Return the configured cleanup time limit for entity `on_stop` hooks.
pub fn EntityManagerOptions::cleanup_limit(
  self : EntityManagerOptions,
) -> @lander_core.TimeLimit {
  self.cleanup_limit
}

///|
/// Return a new `EntityManagerOptions` with `limit`, leaving `self` unchanged.
pub fn EntityManagerOptions::with_max_pending_per_stream(
  self : EntityManagerOptions,
  limit : MaxPendingPerStream,
) -> EntityManagerOptions {
  { ..self, max_pending_per_stream: limit, }
}

///|
/// Return a new `EntityManagerOptions` with `limit`, leaving `self` unchanged.
pub fn EntityManagerOptions::with_max_concurrent_starts(
  self : EntityManagerOptions,
  limit : MaxConcurrentStarts,
) -> EntityManagerOptions {
  { ..self, max_concurrent_starts: limit, }
}

///|
/// Return a new `EntityManagerOptions` with `idle_policy`, leaving `self`
/// unchanged.
pub fn EntityManagerOptions::with_idle_policy(
  self : EntityManagerOptions,
  idle_policy : IdlePolicy,
) -> EntityManagerOptions {
  { ..self, idle_policy, }
}

///|
/// Return a new `EntityManagerOptions` with `mailbox`, leaving `self`
/// unchanged.
pub fn EntityManagerOptions::with_mailbox(
  self : EntityManagerOptions,
  mailbox : @actors_policy.MailboxPolicy,
) -> EntityManagerOptions {
  { ..self, mailbox, }
}

///|
/// Return a new `EntityManagerOptions` with `cleanup_limit`, leaving `self`
/// unchanged.
pub fn EntityManagerOptions::with_cleanup_limit(
  self : EntityManagerOptions,
  cleanup_limit : @lander_core.TimeLimit,
) -> EntityManagerOptions {
  { ..self, cleanup_limit, }
}
