///|
/// Where a queued message comes from.
priv enum Origin {
  /// An ordinary send.
  Plain
  /// An ask. Close calls the function to wake the caller at once.
  Asked(() -> Unit)
  /// A keyed timer of the actor. The message leaves the queue when the timer
  /// is cancelled or replaced.
  Timed(TimerTag)
}

///|
/// The identity of one start of a keyed timer. A replacement gets another tag.
priv struct TimerTag {
  /// True after cancel or replacement: no receive gets a message of this tag.
  mut stale : Bool
  /// The number of queued messages with this tag.
  mut queued : Int32
  /// True while the timer can send another message.
  mut running : Bool
  /// Called when the timer has ended and no message of it is queued.
  mut release : () -> Unit
}

///|
/// Release the key when nothing of the timer is left.
fn TimerTag::release_if_done(self : TimerTag) -> Unit {
  if !self.running && self.queued == 0 {
    (self.release)()
  }
}

///|
/// Count one message of this origin that left the queue.
fn Origin::left_queue(self : Origin) -> Unit {
  if self is Timed(tag) {
    tag.queued -= 1
    tag.release_if_done()
  }
}

///|
/// The queue of one actor. Producers append at the tail. Only the runner, the
/// close operations and the cancel of a keyed timer remove messages. Messages
/// that a selective receive skips stay in the queue and count against the
/// capacity; there is no second store.
priv struct Mailbox[M] {
  queue : @deque.Deque[M]
  /// The origin of each queued message.
  origins : @deque.Deque[Origin]
  /// The first message that the current selective receive has not tested. The
  /// removal of an earlier message moves it, so it stays valid during a wait.
  mut cursor : Int32
  /// True while a selector tests the message at the cursor. Messages of a
  /// cancelled timer then stay until the selector returns.
  mut testing : Bool
  /// True when a cancel during a test left stale messages in the queue.
  mut has_stale : Bool
  limit : Int32?
  /// False after close or drain: no message can enter.
  mut admitting : Bool
  /// True after the first close.
  mut closed : Bool
  /// The runner waits here for an arrival or for close.
  arrivals : @lander_runtime.Cond
  /// Producers wait here for free space or for close.
  space : @lander_runtime.Cond
  /// The number of producers that wait for space now.
  mut waiting_producers : Int32
  /// Publish an undelivered event for a message, when the owner scope has a
  /// runtime event channel. `None` does no work.
  mut undelivered : ((M, Undelivered) -> Unit)?
  /// The clock of the owner scope.
  clock : Clock
}

///|
fn[M] Mailbox::new(policy : @policy.MailboxPolicy, clock : Clock) -> Mailbox[M] {
  let limit = match policy {
    Bounded(capacity) => Some(capacity.to_int())
    Unbounded => None
  }
  {
    queue: @deque.Deque([]),
    origins: @deque.Deque([]),
    cursor: 0,
    testing: false,
    has_stale: false,
    limit,
    admitting: true,
    closed: false,
    arrivals: @lander_runtime.Cond(),
    space: @lander_runtime.Cond(),
    waiting_producers: 0,
    undelivered: None,
    clock,
  }
}

///|
/// A mailbox that holds `messages` and admits no more, for the test runner.
fn[M] Mailbox::fixed(messages : Array[M], admitting~ : Bool) -> Mailbox[M] {
  {
    queue: @deque.Deque(messages),
    origins: @deque.Deque(Array::make(messages.length(), Plain)),
    cursor: 0,
    testing: false,
    has_stale: false,
    limit: None,
    admitting,
    closed: false,
    arrivals: @lander_runtime.Cond(),
    space: @lander_runtime.Cond(),
    waiting_producers: 0,
    undelivered: None,
    clock: Real,
  }
}

///|
fn[M] Mailbox::has_space(self : Mailbox[M]) -> Bool {
  match self.limit {
    Some(limit) => self.queue.length() < limit
    None => true
  }
}

///|
/// Append `message` when there is space. This is the admission commit point:
/// it does not suspend, so a cancellation cannot interrupt it.
fn[M] Mailbox::admit(
  self : Mailbox[M],
  message : M,
  origin : Origin,
) -> @policy.Admission {
  if !self.admitting {
    Closed
  } else if self.has_space() {
    self.queue.push_back(message)
    self.origins.push_back(origin)
    if origin is Timed(tag) {
      tag.queued += 1
    }
    self.clock.step()
    self.arrivals.broadcast()
    Accepted
  } else {
    Full
  }
}

///|
/// Publish that `message` was not delivered, when a channel is present.
fn[M] Mailbox::report(
  self : Mailbox[M],
  message : M,
  reason : Undelivered,
) -> Unit {
  if self.undelivered is Some(report) {
    report(message, reason)
  }
}

///|
/// Admit `message` without waiting, and report a rejection as undelivered.
fn[M] Mailbox::offer(self : Mailbox[M], message : M) -> @policy.Admission {
  let admission = self.admit(message, Plain)
  match admission {
    Accepted => ()
    Full => self.report(message, Full)
    Closed => self.report(message, Closed)
  }
  admission
}

///|
/// Wait for space, then admit. Report the message as undelivered and give
/// false when the mailbox admits no more messages. A cancellation while the producer waits leaves no message, and
/// the condition variable removes the waiter.
async fn[M] Mailbox::admit_when_space(
  self : Mailbox[M],
  message : M,
  origin : Origin,
) -> Bool noraise {
  for ;; {
    match self.admit(message, origin) {
      Accepted => return true
      Closed => {
        self.report(message, Closed)
        return false
      }
      Full => {
        self.waiting_producers += 1
        defer {
          self.waiting_producers -= 1
        }
        self.space.wait()
        // Free space can wake a producer that is cancelled before it runs.
        // The wait then ends normally, so check here: a cancelled producer
        // admits nothing. Every producer wakes, so the space is not lost.
        if @lander_runtime.is_being_cancelled() {
          @lander_runtime.pause()
        }
      }
    }
  }
}

///|
/// Like `admit_when_space`, but raise `Closed` when the mailbox admits no more
/// messages.
async fn[M] Mailbox::put(
  self : Mailbox[M],
  address : ActorAddress,
  message : M,
  discard? : () -> Unit,
) -> Unit raise ActorError {
  let origin = match discard {
    Some(discard) => Asked(discard)
    None => Plain
  }
  if !self.admit_when_space(message, origin) {
    fail_unless_cancelled(ActorError::Closed(address))
  }
}

///|
/// Reject later admission and wake all waiters, but keep the queued messages
/// for the runner. Drain uses it.
fn[M] Mailbox::seal(self : Mailbox[M]) -> Unit {
  self.admitting = false
  self.arrivals.broadcast()
  self.space.broadcast()
}

///|
/// Reject later admission, remove the queued messages, wake their askers and
/// all waiters. The first close gives the removed messages, oldest first;
/// later closes give `None`. The caller gets the messages, so they are not
/// reported as undelivered.
fn[M] Mailbox::close(self : Mailbox[M]) -> Array[M]? {
  let first = !self.closed
  let pending = self.clear(_ => ())
  if first {
    Some(pending)
  } else {
    None
  }
}

///|
/// Like `close`, but report each removed message as discarded, oldest first,
/// and give nothing. Stop, cancellation and failure use it.
fn[M] Mailbox::discard(self : Mailbox[M]) -> Unit {
  ignore(self.clear(message => self.report(message, Discarded)))
}

///|
/// Reject later admission, remove the queued messages and wake all waiters.
/// Call `removed` for each message, oldest first, then wake its asker. The
/// messages of a cancelled timer are not part of the result.
fn[M] Mailbox::clear(self : Mailbox[M], removed : (M) -> Unit) -> Array[M] {
  self.admitting = false
  self.closed = true
  self.remove_stale()
  let pending = self.queue.iter().collect()
  let origins = self.origins.iter().collect()
  self.queue.clear()
  self.origins.clear()
  self.arrivals.broadcast()
  self.space.broadcast()
  for message in pending {
    removed(message)
  }
  for origin in origins {
    origin.left_queue()
    if origin is Asked(discard) {
      discard()
    }
  }
  pending
}

///|
/// Remove and give the queued message at `index`.
fn[M] Mailbox::take_at(self : Mailbox[M], index : Int32) -> M {
  let message = self.queue.remove(index)
  self.origins.remove(index).left_queue()
  if self.waiting_producers > 0 {
    self.space.broadcast()
  }
  message
}

///|
/// Make each queued message of `tag` stale and remove it. During the test of a
/// selector, the removal waits until the selector returns.
fn[M] Mailbox::drop_timed(self : Mailbox[M], tag : TimerTag) -> Unit {
  tag.stale = true
  if tag.queued == 0 {
    return
  }
  if self.testing {
    self.has_stale = true
  } else {
    self.remove_stale()
  }
}

///|
/// Remove every stale message and keep the cursor on its message.
fn[M] Mailbox::remove_stale(self : Mailbox[M]) -> Unit {
  self.has_stale = false
  let mut removed = false
  for index = self.origins.length() - 1; index >= 0; index = index - 1 {
    if self.origins.at(index) is Timed({ stale: true, .. }) {
      ignore(self.queue.remove(index))
      self.origins.remove(index).left_queue()
      if index < self.cursor {
        self.cursor -= 1
      }
      removed = true
    }
  }
  if removed {
    self.clock.step()
    self.space.broadcast()
  }
}

///|
/// End the test of the message at the cursor. Give false when the selector
/// itself removed the message: it closed the mailbox, or it cancelled the
/// timer of the message. The cursor is then on the next message to test.
fn[M] Mailbox::end_test(self : Mailbox[M]) -> Bool {
  self.testing = false
  guard self.cursor < self.queue.length() else { return false }
  guard self.has_stale else { return true }
  let stale = self.origins.at(self.cursor) is Timed({ stale: true, .. })
  self.remove_stale()
  !stale
}
