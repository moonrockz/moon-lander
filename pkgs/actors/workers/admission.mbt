///|
/// A pool needs room for pending callers and a separate, bounded wait list.
#derive(Eq, Debug)
pub(all) suberror QueueLimitError {
  NonPositivePending(Int32)
  NonPositiveWaiters(Int32)
}

///|
/// Pool-wide limits. Active calls do not consume pending permits.
#derive(Eq, Debug)
pub struct QueueLimits {
  priv pending : Int32
  priv waiters : Int32
}

///|
/// Both limits must be positive. No storage is allocated up front.
pub fn QueueLimits::QueueLimits(
  pending~ : Int32,
  waiters~ : Int32,
) -> QueueLimits raise QueueLimitError {
  if pending <= 0 {
    raise NonPositivePending(pending)
  }
  if waiters <= 0 {
    raise NonPositiveWaiters(waiters)
  }
  { pending, waiters, }
}

///|
/// Maximum number of admitted callers waiting for dispatch.
pub fn QueueLimits::pending(self : QueueLimits) -> Int32 {
  self.pending
}

///|
/// Maximum number of producers waiting for admission.
pub fn QueueLimits::waiters(self : QueueLimits) -> Int32 {
  self.waiters
}

///|
/// An absolute deadline in the local scheduler's clock domain.
#derive(Eq, Compare, Debug)
pub struct Deadline {
  priv at : Int64
}

///|
/// Start a budget once. Pass the same deadline through all subsequent waits.
pub fn Deadline::after(budget : @lander_core.TimeLimit) -> Deadline {
  {
    at: add_millis(WorkerTime(@runtime.now()), budget.to_millis().to_int64()).to_int64(),
  }
}

///|
fn Deadline::remaining_at(self : Deadline, now : Int64) -> Int32 {
  if now >= self.at {
    return 0
  }
  let remaining = self.at - now
  // A clock step backwards may exceed the timer range or wrap the difference.
  if remaining < 0L || remaining > 2147483647L {
    2147483647
  } else {
    remaining.to_int()
  }
}

///|
/// Milliseconds left on the scheduler clock, or zero at and after expiry.
pub fn Deadline::remaining_ms(self : Deadline) -> Int32 {
  self.remaining_at(@runtime.now())
}

///|
/// True at and after the deadline.
pub fn Deadline::expired(self : Deadline) -> Bool {
  self.remaining_ms() == 0
}

///|
/// What to do when no pending permit is free. All waits obey the request
/// deadline and the separate limit on blocked producers.
#derive(Eq, Debug)
pub(all) enum AdmissionPolicy {
  Reject
  Suspend
  WaitUntil(Deadline)
}

///|
/// The phase in which a request ran out of time.
#derive(Eq, Debug)
pub(all) enum ExpiryPhase {
  Admission
  Queued
  Execution
}

///|
/// WaitUntil can shorten the request budget for admission only.
fn AdmissionPolicy::cutoff(
  self : AdmissionPolicy,
  request : Deadline?,
) -> Deadline? {
  match (self, request) {
    (WaitUntil(limit), Some(end)) if end < limit => request
    (WaitUntil(limit), _) => Some(limit)
    _ => request
  }
}

///|
/// A linked hash map preserves FIFO order and removes a cancelled waiter
/// without scanning the list. Only the producer holds the request body.
priv struct AdmissionGate {
  limits : QueueLimits
  waiters : Map[Int64, @runtime.Cond]
  mut ticket : Int64
  mut used : Int32
  mut closed : Bool
}

///|
fn AdmissionGate::AdmissionGate(limits : QueueLimits) -> AdmissionGate {
  { limits, waiters: {}, ticket: 0L, used: 0, closed: false, }
}

///|
fn AdmissionGate::pending(self : AdmissionGate) -> Int32 {
  self.used
}

///|
fn AdmissionGate::waiting(self : AdmissionGate) -> Int32 {
  self.waiters.length()
}

///|
/// The holder releases the same permit at dispatch or on early termination.
priv struct Permit {
  gate : AdmissionGate
  mut released : Bool
}

///|
fn AdmissionGate::notify_head(self : AdmissionGate) -> Unit {
  if !self.closed &&
    !self.waiters.is_empty() &&
    self.pending() < self.limits.pending() {
    if self.waiters.values().next() is Some(head) {
      head.signal()
    }
  }
}

///|
fn Permit::release(self : Permit) -> Unit {
  if self.released {
    return
  }
  self.released = true
  self.gate.used -= 1
  self.gate.notify_head()
}

///|
fn AdmissionGate::close(self : AdmissionGate) -> Unit {
  self.closed = true
  for waiter in self.waiters.values() {
    waiter.signal()
  }
  self.waiters.clear()
}

///|
/// A wake grants the right to check again. Only the caller at the head
/// can reserve a permit, even if another producer arrives before it resumes.
async fn AdmissionGate::await_turn(
  self : AdmissionGate,
  ticket : Int64,
  signal : @runtime.Cond,
) -> Unit noraise {
  while !self.closed &&
        (
          self.used == self.limits.pending() ||
          self.waiters.keys().next() != Some(ticket)
        ) {
    signal.wait()
  }
}

///|
async fn AdmissionGate::acquire(
  self : AdmissionGate,
  policy : AdmissionPolicy,
  deadline : Deadline?,
) -> Permit raise WorkerPoolError {
  if self.closed {
    raise Stopping
  }
  if @runtime.is_being_cancelled() {
    raise Cancelled
  }
  let cutoff = policy.cutoff(deadline)
  if cutoff is Some(limit) && limit.expired() {
    raise Expired(Admission)
  }
  if self.used < self.limits.pending() && self.waiters.is_empty() {
    self.used += 1
    return { gate: self, released: false, }
  }
  if policy is Reject || self.waiting() >= self.limits.waiters() {
    raise Overloaded
  }
  let ticket = self.ticket
  self.ticket += 1L
  let signal = @runtime.Cond()
  self.waiters[ticket] = signal
  defer {
    self.waiters.remove(ticket)
    self.notify_head()
  }
  match cutoff {
    None => self.await_turn(ticket, signal)
    Some(limit) => {
      let remaining = limit.remaining_ms()
      if remaining == 0 {
        raise Expired(Admission)
      }
      let ready = @runtime.with_timeout_opt(remaining, () => {
        self.await_turn(ticket, signal)
      }) catch {
        _ => raise Cancelled
      }
      if self.closed {
        raise Stopping
      }
      if ready is None || limit.expired() {
        raise Expired(Admission)
      }
    }
  }
  if self.closed {
    raise Stopping
  }
  // Cancellation can race a signal. Transfer the turn to the next waiter
  // before reserving any capacity for a cancelled task.
  if @runtime.is_being_cancelled() {
    raise Cancelled
  }
  self.used += 1
  { gate: self, released: false, }
}
