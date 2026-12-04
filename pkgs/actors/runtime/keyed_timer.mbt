///|
/// One active key of a timer table.
priv struct KeyedTimer {
  tag : TimerTag
  timer : Timer
}

///|
/// The timers of one actor, each with a key of the application type `K`,
/// usually a small enum. `ActorContext::timers` makes it. A key holds at most
/// one timer. All timers stop when the actor ends.
///
/// A receive never gets a message of a timer that was cancelled or replaced,
/// also when the message was already in the mailbox. `Scope::send_after` and
/// `Scope::send_repeated` keep admitted messages instead.
pub struct Timers[M, K] {
  priv mailbox : Mailbox[M]
  priv owner : Scope
  priv entries : Map[K, KeyedTimer]
}

///|
/// A new table of timers that send to this actor. Each call gives a separate
/// table with its own keys, so call it once and keep the table. The key type
/// does not occur in the arguments, so annotate the result.
pub fn[M, K : Eq + Hash] ActorContext::timers(
  self : ActorContext[M],
) -> Timers[M, K] {
  { mailbox: self.target.mailbox, owner: self.children, entries: Map([]), }
}

///|
/// Cancel the timer of `key`, then start a timer with this key.
fn[M, K : Eq + Hash] Timers::start(
  self : Timers[M, K],
  key : K,
  delays : Iter[@lander_core.TimeLimit],
  message : M,
) -> Unit raise ActorError {
  guard self.owner.open else { raise ScopeClosed }
  self.cancel(key)
  let tag = { stale: false, queued: 0, running: true, release: () => (), }
  tag.release = () => {
    if self.entries.get(key) is Some(entry) && physical_equal(entry.tag, tag) {
      self.entries.remove(key)
    }
  }
  let timer = self.owner.start_timer(
    delays,
    () => self.mailbox.admit_when_space(message, Timed(tag)),
    on_end=() => {
      tag.running = false
      tag.release_if_done()
    },
  )
  self.entries[key] = { tag, timer, }
}

///|
/// Send `message` to the actor once, after `delay`. A timer with the same key
/// is cancelled first. The send waits while the mailbox is full. Raise
/// `ScopeClosed` when the actor has ended.
pub fn[M, K : Eq + Hash] Timers::start_single(
  self : Timers[M, K],
  key : K,
  delay : @lander_core.TimeLimit,
  message : M,
) -> Unit raise ActorError {
  self.start(key, Iter::singleton(delay), message)
}

///|
/// Send `message` to the actor after each delay of `schedule`, with the rules
/// of `Scope::send_repeated`. A timer with the same key is cancelled first.
/// Raise `ScopeClosed` when the actor has ended.
pub fn[M, K : Eq + Hash] Timers::start_repeated(
  self : Timers[M, K],
  key : K,
  schedule : @policy.Schedule,
  message : M,
) -> Unit raise ActorError {
  self.start(key, schedule.delays(), message)
}

///|
/// Stop the timer of `key` and remove its queued messages. The other messages
/// keep their order. A key without a timer does nothing.
pub fn[M, K : Eq + Hash] Timers::cancel(self : Timers[M, K], key : K) -> Unit {
  guard self.entries.get(key) is Some(entry) else { return }
  self.entries.remove(key)
  ignore(entry.timer.cancel())
  self.mailbox.drop_timed(entry.tag)
}
