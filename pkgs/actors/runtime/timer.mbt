///|
/// What `Timer::cancel` did.
#derive(Eq, Debug)
pub(all) enum CancelOutcome {
  /// The timer sends no more messages. A message that a repeated timer sent
  /// before stays queued.
  Stopped
  /// The timer had already sent its last message. The message stays queued.
  AlreadyFired
}

///|
pub extend CancelOutcome with Eq::{equal, not_equal}

///|
pub extend CancelOutcome with @debug.Debug::{to_repr}

///|
priv enum TimerState {
  /// The timer can send another message.
  Pending
  /// Cancel, the end of the scope or a closed destination stopped the timer.
  Stopped
  /// The destination admitted the last message.
  Fired
}

///|
/// The handle of a message send that a scope does later, once or on a
/// schedule. The scope stops the timer when it ends, so a program can ignore
/// the handle.
pub struct Timer {
  priv mut state : TimerState
  priv mut cancel_task : () -> Unit
}

///|
/// Stop the timer. An admitted message stays queued. For an actor, `Stopped`
/// means that no message follows, also when the timer waits for space in a
/// full mailbox. For another destination, a waiting send that is in progress
/// can still complete.
pub fn Timer::cancel(self : Timer) -> CancelOutcome {
  match self.state {
    Pending => {
      self.state = Stopped
      (self.cancel_task)()
      Stopped
    }
    Stopped => Stopped
    Fired => AlreadyFired
  }
}

///|
/// Start a timer of this scope: wait for each delay, then call `send`, which
/// gives false when the destination is closed. Each delay starts when the
/// previous `send` returns; the first one starts now. `on_end` runs once when
/// the task of the timer ends.
fn Scope::start_timer(
  self : Scope,
  delays : Iter[@lander_core.TimeLimit],
  send : async () -> Bool,
  on_end~ : () -> Unit = () => (),
) -> Timer raise ActorError {
  guard self.open else { raise ScopeClosed }
  let timer = { state: Pending, cancel_task: () => (), }
  let next_alarm = () => {
    delays.next().map(delay => self.clock.alarm(delay.to_millis().to_int64()))
  }
  let alarm = Ref(next_alarm())
  let release = self.on_exit(() => ignore(timer.cancel()))
  let run = async fn() -> Unit {
    while alarm.val is Some(current) {
      current.wait()
      guard send() else {
        timer.state = Stopped
        return
      }
      alarm.val = next_alarm()
    }
    timer.state = Fired
  }
  timer.cancel_task = (self.spawn_task)(() => {
    defer {
      if alarm.val is Some(current) {
        current.stop()
      }
      release()
      on_end()
    }
    run()
  })
  timer
}

///|
/// Wait for admission of `message`. Give false when the destination is closed.
async fn[M] send_unless_closed(target : Subject[M], message : M) -> Bool {
  target.send(message) catch {
    Closed(_) | DestinationClosed => return false
    error => raise error
  }
  true
}

///|
/// Send `message` to `target` once, after `delay`. The send follows the
/// admission rules of the destination: it waits while a bounded mailbox is
/// full, and it drops no message. When the destination is closed, the timer
/// ends without an error. The timer ends with this scope. Raise `ScopeClosed`
/// for an ended scope.
pub fn[M] Scope::send_after(
  self : Scope,
  target : Subject[M],
  delay : @lander_core.TimeLimit,
  message : M,
) -> Timer raise ActorError {
  self.start_timer(Iter::singleton(delay), () => {
    send_unless_closed(target, message)
  })
}

///|
/// Send `message` to `target` after each delay of `schedule`. A delay starts
/// when the destination has admitted the previous message, so messages do not
/// pile up behind a full mailbox. The sends stop at the end of the schedule,
/// on `Timer::cancel`, when this scope ends or when the destination closes; a
/// closed destination is not an error. Each send gives the same `message`
/// value, so use an immutable message. Raise `ScopeClosed` for an ended scope.
pub fn[M] Scope::send_repeated(
  self : Scope,
  target : Subject[M],
  schedule : @policy.Schedule,
  message : M,
) -> Timer raise ActorError {
  self.start_timer(schedule.delays(), () => send_unless_closed(target, message))
}
