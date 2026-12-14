///|
/// Key equality must compare the original keys, including on a hash collision.
/// FirstAvailable is for jobs any member can execute.
pub(all) enum DispatchPolicy[Q] {
  Keyed((Q) -> UInt64, (Q, Q) -> Bool)
  FirstAvailable
}

///|
/// Durations in observations use the runtime clock, in milliseconds.
#derive(Eq, Debug)
pub(all) enum PoolEvent {
  Snapshot
  Submitted
  Dispatched(Slot)
  Completed(Slot, Int64)
  DeadlineExpired(ExpiryPhase)
  Rejected
  Grew(Slot)
  Removed(Slot)
  StartupFailed(Slot)
  Handoff
  Stop
}

///|
/// A point-in-time observation. No key or payload leaves the pool.
#derive(Eq, Debug)
pub struct PoolMetrics {
  slots : Int32
  live : Int32
  ready : Int32
  pending : Int32
  waiting : Int32
  revision : Int64
  reason : PoolEvent
}

///|
priv struct Recipient[R] {
  permit : Permit
  deadline : Deadline?
  done : @runtime.Cond
  mut result : Result[R, WorkerPoolError]?
}

///|
fn[R] Recipient::settle(
  self : Recipient[R],
  value : Result[R, WorkerPoolError],
) -> Unit {
  if self.result is None {
    self.result = Some(value)
    self.permit.release()
    self.done.signal()
  }
}

///|
async fn[R] Recipient::wait(self : Recipient[R]) -> Unit noraise {
  while self.result is None {
    self.done.wait()
  }
}

///|
/// A reservation refers to this same object through a handoff. A slot
/// receives its own transport call ID only after accepting the reservation.
priv struct WorkItem[Q, R] {
  request : Q
  priority : CallPriority
  submitted : Int64
  dispatched : (Slot) -> Unit
  recipients : Array[Recipient[R]]
  mut owner : Slot?
  mut reserved : Bool
  mut started : Int64?
  mut expire_shared : (() -> Unit)?
  mut finished : Bool
}

///|
fn[Q, R] WorkItem::prune(
  self : WorkItem[Q, R],
  now~ : Int64 = @runtime.now(),
) -> Unit {
  self.recipients.retain(recipient => {
    if recipient.deadline is Some(limit) && limit.remaining_at(now) == 0 {
      recipient.settle(
        Err(Expired(if self.started is None { Queued } else { Execution })),
      )
    }
    recipient.result is None
  })
}

///|
fn[Q, R] WorkItem::finish(
  self : WorkItem[Q, R],
  outcome : Result[R, WorkerPoolError],
) -> Unit {
  self.finished = true
  self.expire_shared = None
  self.prune()
  for recipient in self.recipients {
    recipient.settle(outcome)
  }
  self.recipients.clear()
}

///|
/// The transport can run until the last recipient expires. Each recipient
/// also waits on its own deadline. Cancellation alone never aborts a call.
fn[Q, R] WorkItem::begin(
  self : WorkItem[Q, R],
  timeout : Int32,
  now~ : Int64 = @runtime.now(),
) -> Int32? {
  self.prune(now~)
  if self.recipients.is_empty() || self.finished {
    return None
  }
  self.started = Some(now)
  let mut longest = 0
  for recipient in self.recipients {
    recipient.permit.release()
    match recipient.deadline {
      None => longest = timeout
      Some(limit) => longest = longest.max(limit.remaining_at(now))
    }
  }
  Some(longest.min(timeout))
}

///|
/// Logical slot actors live for the pool lifetime, even across removal.
/// Their session generation and the pool's monotonic offer order never
/// reset when a logical ID is reused.
priv struct ReadyCredit {
  slot : Slot
  generation : Int64
  order : Int64
}

///|
fn ReadyCredit::valid(
  self : ReadyCredit,
  slot : Slot,
  generation : Int64,
  consumed : Int64,
) -> Bool {
  self.slot == slot && self.generation == generation && self.order > consumed
}
