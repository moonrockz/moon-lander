// On wasm-gc, the contract runs on the scheduler kernel. The engine holds one
// private scheduler for the program; a driver moves it with the `engine_`
// functions below (design add-runtime-scheduler, ENG-2).

///|
/// The one scheduler of the program on wasm-gc. It is private: applications
/// use the contract functions and a driver.
let scheduler : @kernel.Scheduler = @kernel.Scheduler::new()

///|
/// The cancellation state of one task of the engine.
priv struct TaskState {
  mut cancelled : Bool
  mut protection : Int32
  mut cancel_wait : (() -> Unit)?
}

///|
fn TaskState::new() -> TaskState {
  { cancelled: false, protection: 0, cancel_wait: None, }
}

///|
/// The task that a run step runs at this moment. Each wait of the engine
/// restores it when the task continues.
let current_task : Ref[TaskState?] = Ref(None)

///|
/// The state of the task that runs now, or `None` outside a task.
fn active_task() -> TaskState? {
  if scheduler.is_running() {
    current_task.val
  } else {
    None
  }
}

///|
/// Deliver a cancellation to `task`: set its mark and, when the task waits
/// without protection, end that wait.
fn TaskState::deliver_cancel(self : TaskState) -> Unit {
  self.cancelled = true
  if self.protection == 0 && self.cancel_wait is Some(fire) {
    self.cancel_wait = None
    fire()
  }
}

///|
/// How one wait of the engine ends.
priv enum WaitOutcome[T] {
  Got(T)
  CancelledWait
}

///|
/// The one wait function of the engine (design add-runtime-scheduler, ENG-2).
/// `poll` tries to end the wait at once. `register` stores the wake-up and
/// gives back an abandon step that detaches the wait. The function delivers a
/// cancellation to the task at the wait, honors a protection step, and applies
/// EMB-1 to a wait that starts outside a task.
async fn[T] engine_wait(
  poll : () -> T?,
  register : ((T) -> Unit) -> () -> Unit,
) -> T noraise {
  if poll() is Some(value) {
    return value
  }
  let task = active_task()
  match task {
    Some(state) =>
      if state.cancelled && state.protection == 0 {
        @kernel.cancel_signal()
      }
    None =>
      // EMB-1: outside a task, first run the ready tasks with no clock
      // change. When the wait can then end, it ends.
      if !scheduler.is_running() {
        scheduler.drain()
        if poll() is Some(value) {
          return value
        }
      }
  }
  let outcome : WaitOutcome[T] = scheduler.suspend(wake => {
    let abandon = register(value => wake(Got(value)))
    if task is Some(state) && state.protection == 0 {
      state.cancel_wait = Some(() => {
        abandon()
        wake(CancelledWait)
      })
    }
  })
  current_task.val = task
  if task is Some(state) {
    state.cancel_wait = None
  }
  match outcome {
    Got(value) => value
    CancelledWait => @kernel.cancel_signal()
  }
}

///|
/// Yield: the task continues after each task that is ready now. A
/// cancellation arrives at this wait.
pub async fn pause() -> Unit noraise {
  engine_wait(() => None, wake => {
    wake(())
    () => ()
  })
}

///|
/// Wait `millis` milliseconds on the clock of the engine. A cancellation
/// arrives at this wait and drops the timer.
pub async fn sleep(millis : Int32) -> Unit noraise {
  engine_wait(() => None, wake => {
    let timer = scheduler.wake_after(millis.to_int64(), () => wake(()))
    () => timer.cancel()
  })
}

///|
/// The current time of the engine in milliseconds. A driver supplies it; with
/// no driver it stays at zero.
pub fn now() -> Int64 {
  scheduler.now().to_millis()
}

///|
/// Whether the current task got a cancellation. Inside `protect_from_cancel`
/// the result is false, like the shielded check of core async. Outside a
/// task the result is false.
pub fn is_being_cancelled() -> Bool {
  active_task() is Some(state) && state.cancelled && state.protection == 0
}

///|
/// Run `step` to its end: a cancellation does not interrupt its waits. The
/// cancellation continues at the next wait after the step.
pub async fn[X] protect_from_cancel(step : async () -> X) -> X nocancel {
  // The protection mark stops every delivery of the signal inside the step,
  // so the handler of this capture never runs.
  @kernel.capture_cancel(handler=() => panic(), () => {
    match active_task() {
      None => step()
      Some(state) => {
        state.protection += 1
        defer {
          state.protection -= 1
        }
        step()
      }
    }
  })
}

///|
/// Run `step` and give its value, or `None` when a cancellation ends the
/// step. The cancellation mark of the task stays set.
pub async fn[X] handle_cancellation(step : async () -> X) -> X? {
  @kernel.capture_cancel(() => Some(step()), handler=() => None)
}

///|
/// Remove every task and timer of the engine. A driver calls it at the start
/// of a run, so tasks that a failed run left cannot change the run.
pub fn engine_reset() -> Unit {
  scheduler.reset()
  current_task.val = None
}

///|
/// Start `work` as a task of the engine. Drivers call it; applications use
/// `with_task_group` or a spawn of a group.
pub fn engine_start(work : async () -> Unit noraise) -> Unit {
  scheduler.spawn(work)
}

///|
/// Run one step of the engine at `time` with `budget` and report the next
/// action. Drivers call it in their loop.
pub fn engine_step(
  time : @kernel.Instant,
  budget : @kernel.StepBudget,
) -> @kernel.Next {
  scheduler.step(time, budget)
}
