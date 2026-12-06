///|
/// The one source of time of the runtime. Receive time limits, ask deadlines,
/// cleanup budgets and timers read the time and wait only through it.
priv enum Clock {
  /// The time of the `moonbitlang/core/async` event loop.
  Real
  /// The time that a test moves by hand.
  Test(TestClock)
}

///|
/// The time now in milliseconds. Only differences have a meaning.
fn Clock::now(self : Clock) -> Int64 {
  match self {
    Real => @lander_runtime.now()
    Test(clock) => clock.now
  }
}

///|
/// Record that the runtime made a step. A test clock does not move on while
/// the runtime makes steps.
fn Clock::step(self : Clock) -> Unit {
  if self is Test(clock) {
    clock.steps += 1
  }
}

///|
/// True when a batch of messages that started at `start` must let other tasks
/// run. A test clock does not move during a batch, and the real time must not
/// change the order of a test, so each full batch yields.
fn Clock::batch_is_over(self : Clock, start : Int64) -> Bool {
  match self {
    Real => @lander_runtime.now() - start >= BATCH_SLICE_MS
    Test(_) => true
  }
}

///|
/// Start a wait of `millis` milliseconds from now. The wait starts at this
/// call, not when a task waits for it.
fn Clock::alarm(self : Clock, millis : Int64) -> Alarm {
  let due = self.now() + millis
  match self {
    Real => RealAlarm(due)
    Test(clock) => TestAlarm(clock, clock.schedule(due))
  }
}

///|
/// Run `work` for at most `millis` milliseconds. Give `None` when the time
/// ends first, after `work` has ended. When `work` absorbs the cancellation
/// and returns, give its result. A cancellation of the caller passes.
async fn[X] Clock::within(
  self : Clock,
  millis : Int64,
  work : async () -> X,
) -> X? {
  let alarm = self.alarm(millis)
  defer alarm.stop()
  let result = Ref(None)
  let ended = @lander_runtime.handle_cancellation(() => {
    @lander_runtime.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        alarm.wait()
        group.return_immediately()
      })
      result.val = Some(work())
    })
  })
  if result.val is None && ended is None {
    // The caller is cancelled, so `pause` raises the cancellation again.
    @lander_runtime.pause()
  }
  result.val
}

///|
/// One wait for a moment of a clock.
priv enum Alarm {
  RealAlarm(Int64)
  TestAlarm(TestClock, TestWait)
}

///|
/// Wait until the moment. A cancellation wins over a moment that came at the
/// same time, so a cancelled task does not go on after the wait.
async fn Alarm::wait(self : Alarm) -> Unit {
  match self {
    RealAlarm(due) => {
      let left = due - @lander_runtime.now()
      if left > 0L {
        @lander_runtime.sleep(left.to_int())
      }
    }
    TestAlarm(_, wait) => if !wait.fired { wait.woken.wait() }
  }
  if @lander_runtime.is_being_cancelled() {
    @lander_runtime.pause()
  }
}

///|
/// Forget the moment. Nothing happens when it has passed.
fn Alarm::stop(self : Alarm) -> Unit {
  match self {
    RealAlarm(_) => ()
    TestAlarm(clock, wait) => clock.remove(wait)
  }
}

///|
/// The number of scheduler rounds without a runtime step after which a test
/// clock sees the woken tasks as settled. `moonbitlang/core/async` has no
/// operation that runs ready tasks until none is ready. It runs them in strict
/// first-in, first-out rounds: a woken task runs in the next round, and a time
/// limit that ends takes three rounds and one more for each nested task group.
/// So this number covers ordinary async work between two runtime steps.
const QUIET_ROUNDS : Int32 = 16

///|
/// One registered wait of a test clock.
priv struct TestWait {
  due : Int64
  mut fired : Bool
  woken : @lander_runtime.Cond
}

///|
/// A clock for tests. It starts at zero and moves only when a test calls
/// `advance`, also when every task waits. Give it to `scope` or `run_script`:
/// then receive time limits, ask deadlines, cleanup limits and timers use it,
/// and a test needs no real waiting. A wait that the test does not reach never
/// ends, so a test must also advance the clock for a cleanup that must time
/// out.
pub struct TestClock {
  priv mut now : Int64
  /// The waits that are not due, in deadline order, ties in schedule order.
  priv waits : Array[TestWait]
  /// The number of runtime steps. Only a change has a meaning.
  priv mut steps : Int64
  /// One `advance` runs at a time.
  priv turn : @lander_runtime.Mutex
}

///|
/// A test clock at zero.
pub fn TestClock::new() -> TestClock {
  { now: 0L, waits: [], steps: 0L, turn: @lander_runtime.Mutex(), }
}

///|
/// Register a wait until `due`, after the waits with the same deadline.
fn TestClock::schedule(self : TestClock, due : Int64) -> TestWait {
  let wait = { due, fired: false, woken: @lander_runtime.Cond(), }
  let mut index = self.waits.length()
  while index > 0 && self.waits[index - 1].due > due {
    index -= 1
  }
  self.waits.insert(index, wait)
  self.steps += 1
  wait
}

///|
fn TestClock::remove(self : TestClock, wait : TestWait) -> Unit {
  guard !wait.fired else { return }
  for index, other in self.waits {
    if physical_equal(other, wait) {
      ignore(self.waits.remove(index))
      self.steps += 1
      return
    }
  }
}

///|
/// Let the ready tasks run until the runtime makes no step for
/// `QUIET_ROUNDS` scheduler rounds.
async fn TestClock::settle(self : TestClock) -> Unit {
  let mut seen = self.steps
  let mut quiet = 0
  while quiet < QUIET_ROUNDS {
    @lander_runtime.pause()
    if self.steps == seen {
      quiet += 1
    } else {
      seen = self.steps
      quiet = 0
    }
  }
}

///|
/// Move the time forward by `limit`. Waits and timers that become due end one
/// at a time, in deadline order, with ties in the order in which they started.
/// The tasks that one wakes run before the next one ends, and new waits of
/// these tasks that are due within `limit` also end. When `advance` returns,
/// the actors have handled their messages and wait again.
///
/// The clock waits until the actor runtime does nothing for 16 scheduler
/// rounds. So it does not wait for real time or I/O, and not for a handler
/// that yields more than 16 times between two actor operations: such a handler
/// can still be in progress when the time moves on. Actors that send messages
/// to each other without an end keep `advance` from returning.
pub async fn TestClock::advance(
  self : TestClock,
  limit : @lander_core.TimeLimit,
) -> Unit {
  self.turn.acquire()
  defer self.turn.release()
  // First let the waits start that the test has already caused.
  self.settle()
  let target = self.now + limit.to_millis().to_int64()
  while self.waits is [first, ..] && first.due <= target {
    ignore(self.waits.remove(0))
    self.now = first.due
    first.fired = true
    first.woken.broadcast()
    self.settle()
  }
  self.now = target
}
