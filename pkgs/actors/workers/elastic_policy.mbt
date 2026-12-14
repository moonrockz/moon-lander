///|
/// A failure to construct a pool policy or a snapshot of its member slots.
#derive(Eq, Debug)
pub(all) suberror ElasticPolicyError {
  InvertedBounds(minimum~ : PoolSize, maximum~ : PoolSize)
  InvalidSlot(Int32)
  EmptyMembership
  DuplicateSlot(Slot)
}

///|
/// Logical slot bounds and the three delays that control membership changes.
#derive(Eq, Debug)
pub struct ElasticPolicy {
  priv minimum : PoolSize
  priv maximum : PoolSize
  priv threshold : @lander_core.TimeLimit
  priv cooldown : @lander_core.TimeLimit
  priv idle : @lander_core.TimeLimit
}

///|
/// Require at least the minimum and at most the maximum number of slots.
/// All durations are positive. Equal bounds disable membership changes.
pub fn ElasticPolicy::ElasticPolicy(
  minimum~ : PoolSize,
  maximum~ : PoolSize,
  threshold~ : @lander_core.TimeLimit,
  cooldown~ : @lander_core.TimeLimit,
  idle~ : @lander_core.TimeLimit,
) -> ElasticPolicy raise ElasticPolicyError {
  if minimum.to_int() > maximum.to_int() {
    raise InvertedBounds(minimum~, maximum~)
  }
  { minimum, maximum, threshold, cooldown, idle, }
}

///|
/// Number of logical slots to keep even when all sessions are idle.
pub fn ElasticPolicy::minimum(self : ElasticPolicy) -> PoolSize {
  self.minimum
}

///|
/// Slot limit, including slots that are starting or retiring.
pub fn ElasticPolicy::maximum(self : ElasticPolicy) -> PoolSize {
  self.maximum
}

///|
/// Time that work must wait before the pool may grow.
pub fn ElasticPolicy::threshold(self : ElasticPolicy) -> @lander_core.TimeLimit {
  self.threshold
}

///|
/// Minimum delay between membership changes.
pub fn ElasticPolicy::cooldown(self : ElasticPolicy) -> @lander_core.TimeLimit {
  self.cooldown
}

///|
/// Time that a slot must have no work before the pool may remove it.
pub fn ElasticPolicy::idle(self : ElasticPolicy) -> @lander_core.TimeLimit {
  self.idle
}

///|
/// Fixed capacity or membership that changes within checked bounds.
#derive(Eq, Debug)
pub(all) enum PoolSizing {
  Fixed(PoolSize)
  Elastic(ElasticPolicy)
}

///|
/// The initial size and lower bound of the pool.
pub fn PoolSizing::minimum(self : PoolSizing) -> PoolSize {
  match self {
    Fixed(size) => size
    Elastic(policy) => policy.minimum()
  }
}

///|
/// The largest number of slots the pool can own at once.
pub fn PoolSizing::maximum(self : PoolSizing) -> PoolSize {
  match self {
    Fixed(size) => size
    Elastic(policy) => policy.maximum()
  }
}

///|
/// Both timers run at once. A resize can occur when the later timer expires.
/// Use the same saturating clock arithmetic as the session supervisor.
fn ElasticPolicy::next_change(
  self : ElasticPolicy,
  since~ : WorkerTime,
  resized_at~ : WorkerTime?,
  growing~ : Bool,
) -> WorkerTime {
  let delay = if growing { self.threshold } else { self.idle }
  let due = add_millis(since, delay.to_millis().to_int64())
  guard resized_at is Some(last) else { return due }
  let cooled = add_millis(last, self.cooldown.to_millis().to_int64())
  if cooled.to_int64() > due.to_int64() {
    cooled
  } else {
    due
  }
}

///|
/// The caller counts all reserved capacity, including pending starts and exits.
fn ElasticPolicy::can_grow(
  self : ElasticPolicy,
  count~ : Int32,
  now~ : WorkerTime,
  waiting_since~ : WorkerTime,
  resized_at~ : WorkerTime?,
) -> Bool {
  count < self.maximum.to_int() &&
  now.to_int64() >=
  self.next_change(since=waiting_since, resized_at~, growing=true).to_int64()
}

///|
/// The caller supplies the start of the uninterrupted idle period of the slot.
fn ElasticPolicy::can_retire(
  self : ElasticPolicy,
  count~ : Int32,
  now~ : WorkerTime,
  idle_since~ : WorkerTime,
  resized_at~ : WorkerTime?,
) -> Bool {
  count > self.minimum.to_int() &&
  now.to_int64() >=
  self.next_change(since=idle_since, resized_at~, growing=false).to_int64()
}
