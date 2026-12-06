///|
/// One timer of the heap: its due time, its start order, its wake-up and
/// whether a cancellation made it dead.
priv struct TimerEntry {
  due : Int64
  seq : Int32
  wake : () -> Unit
  mut dead : Bool
}

///|
/// The handle of a timer. `cancel` makes the kernel drop the wake-up: the
/// timer does not wake its task and does not hold a run open.
struct Timer {
  entry : TimerEntry
}

///|
/// Drop the wake-up of this timer. After the call, the timer cannot make a
/// task ready and does not appear in the report of a run step.
pub fn Timer::cancel(self : Timer) -> Unit {
  self.entry.dead = true
}

///|
/// A cooperative scheduler in MoonBit only: a ready queue, a timer heap and
/// wake-ups. The kernel reads no clock and calls no host function. A driver
/// gives each run step the time and gets the next action (design
/// add-runtime-scheduler, KRN-1).
struct Scheduler {
  ready : @deque.Deque[() -> Unit]
  timers : Array[TimerEntry]
  mut now : Int64
  mut seq : Int32
  mut live : Int32
  mut running : Bool
}

///|
/// What a driver must do after a run step.
pub(all) enum Next {
  /// Tasks are ready: run a step again.
  Ready
  /// No task is ready: the due time of the earliest timer.
  WaitUntil(Instant)
  /// No task is ready and no timer exists. `waiting` tasks still wait for a
  /// wake-up.
  Idle(waiting~ : Int32)
}

///|
/// A new scheduler with no task, no timer and the time zero.
pub fn Scheduler::new() -> Scheduler {
  { ready: Deque([]), timers: [], now: 0L, seq: 0, live: 0, running: false, }
}

///|
/// Remove every task and timer and set the time back to zero. A driver run
/// starts with an empty scheduler, so tasks that a failed run left cannot
/// change the next run.
pub fn Scheduler::reset(self : Scheduler) -> Unit {
  self.ready.clear()
  self.timers.clear()
  self.now = 0L
  self.seq = 0
  self.live = 0
  self.running = false
}

///|
/// Add `work` as a task. It starts in a later run step, after the tasks that
/// are ready before it. `work` must capture the cancellation signal itself
/// when an engine can send one to the task.
pub fn Scheduler::spawn(
  self : Scheduler,
  work : async () -> Unit noraise,
) -> Unit {
  self.live += 1
  self.ready.push_back(() => {
    run_async(() => {
      work()
      self.live -= 1
    })
  })
}

///|
/// Yield: the task continues after each task that is ready now.
pub async fn Scheduler::pause(self : Scheduler) -> Unit noraise {
  suspend_with(wake_up => self.ready.push_back(() => wake_up(())))
}

///|
/// Add a timer that calls `wake` when the supplied time of a run step is at
/// or after the due time, `millis` after the current time of the kernel. The
/// result is a handle: `cancel` drops the wake-up.
pub fn Scheduler::wake_after(
  self : Scheduler,
  millis : Int64,
  wake : () -> Unit,
) -> Timer {
  self.seq += 1
  let entry : TimerEntry = {
    due: self.now + millis,
    seq: self.seq,
    wake,
    dead: false,
  }
  self.push_timer(entry)
  { entry, }
}

///|
/// Wait until the supplied time of a run step is at or after the due time,
/// `millis` after the current time of the kernel.
pub async fn Scheduler::sleep(self : Scheduler, millis : Int64) -> Unit noraise {
  suspend_with(wake_up => ignore(self.wake_after(millis, () => wake_up(()))))
}

///|
/// Wait for one wake-up with a value. `register` gets the wake-up function.
/// Code outside the task can call it: the call makes the task ready for the
/// next run step and does not run the task. A second call has no effect.
pub async fn[T] Scheduler::suspend(
  self : Scheduler,
  register : ((T) -> Unit) -> Unit,
) -> T noraise {
  suspend_with(wake_up => {
    let woken = Ref(false)
    register(value => {
      if !woken.val {
        woken.val = true
        self.ready.push_back(() => wake_up(value))
      }
    })
  })
}

///|
/// The current time of the kernel: the largest time that a run step supplied.
pub fn Scheduler::now(self : Scheduler) -> Instant {
  Instant::from_millis(self.now)
}

///|
/// The count of tasks that started and did not end.
pub fn Scheduler::live(self : Scheduler) -> Int32 {
  self.live
}

///|
/// Whether a run step runs a task at this moment. The engine uses it to see
/// whether a wait starts inside or outside a task.
pub fn Scheduler::is_running(self : Scheduler) -> Bool {
  self.running
}

///|
/// Remove dead timers from the top of the heap, so the report of a run step
/// never names a cancelled timer.
fn Scheduler::prune_timers(self : Scheduler) -> Unit {
  while self.timers.length() > 0 && self.timers[0].dead {
    ignore(self.pop_timer())
  }
}

///|
fn before(a : TimerEntry, b : TimerEntry) -> Bool {
  a.due < b.due || (a.due == b.due && a.seq < b.seq)
}

///|
fn Scheduler::push_timer(self : Scheduler, entry : TimerEntry) -> Unit {
  let heap = self.timers
  heap.push(entry)
  let mut i = heap.length() - 1
  while i > 0 {
    let parent = (i - 1) / 2
    if before(heap[i], heap[parent]) {
      let tmp = heap[i]
      heap[i] = heap[parent]
      heap[parent] = tmp
      i = parent
    } else {
      break
    }
  }
}

///|
fn Scheduler::pop_timer(self : Scheduler) -> TimerEntry {
  let heap = self.timers
  let top = heap[0]
  let last = heap.unsafe_pop()
  if heap.length() > 0 {
    heap[0] = last
    let mut i = 0
    for ;; {
      let left = 2 * i + 1
      let right = left + 1
      let mut least = i
      if left < heap.length() && before(heap[left], heap[least]) {
        least = left
      }
      if right < heap.length() && before(heap[right], heap[least]) {
        least = right
      }
      if least == i {
        break
      }
      let tmp = heap[i]
      heap[i] = heap[least]
      heap[least] = tmp
      i = least
    }
  }
  top
}

///|
/// One run step: take the time from the driver, make the due timers ready,
/// and continue ready tasks until the budget is spent or none is ready. Then
/// report the next action. A supplied time before the last one does not move
/// the time of the kernel back.
pub fn Scheduler::step(
  self : Scheduler,
  now : Instant,
  budget : StepBudget,
) -> Next {
  if now.to_millis() > self.now {
    self.now = now.to_millis()
  }
  while self.timers.length() > 0 && self.timers[0].due <= self.now {
    let entry = self.pop_timer()
    if !entry.dead {
      self.ready.push_back(entry.wake)
    }
  }
  let mut continued = 0
  while continued < budget.to_int() {
    guard self.ready.pop_front() is Some(task) else { break }
    self.running = true
    task()
    self.running = false
    continued += 1
  }
  self.prune_timers()
  if !self.ready.is_empty() {
    Ready
  } else if self.timers.length() > 0 {
    WaitUntil(Instant::from_millis(self.timers[0].due))
  } else {
    Idle(waiting=self.live)
  }
}

///|
/// Run steps with a virtual clock until no task is ready and no timer exists.
/// When no task is ready, the clock moves to the due time of the earliest
/// timer. The result is the end time of the run. Two runs of the same tasks
/// give the same order of events and the same end time.
pub fn Scheduler::run_virtual(self : Scheduler) -> Instant {
  let mut now = Instant::from_millis(self.now)
  for ;; {
    match self.step(now, StepBudget::largest()) {
      Idle(waiting=_) => return now
      Ready => ()
      WaitUntil(due) => now = due
    }
  }
}

///|
/// Run the ready tasks, with no clock change, until no task is ready. The
/// engine uses it for a wait that starts outside a task: work that does not
/// wait ends with no driver (design add-runtime-scheduler, EMB-1).
pub fn Scheduler::drain(self : Scheduler) -> Unit {
  while !self.ready.is_empty() {
    ignore(self.step(Instant::from_millis(self.now), StepBudget::largest()))
  }
}
