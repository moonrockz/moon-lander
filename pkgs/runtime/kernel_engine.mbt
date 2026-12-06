// On wasm-gc, the contract runs on the scheduler kernel. The engine holds one
// private scheduler for the program; a driver moves it with the `engine_`
// functions below (design add-runtime-scheduler, ENG-2).

///|
/// The one scheduler of the program on wasm-gc. It is private: applications
/// use the contract functions and a driver.
let scheduler : @kernel.Scheduler = @kernel.Scheduler::new()

///|
/// A group of tasks. `with_task_group` makes one and ends after its tasks.
struct TaskGroup {
  mut pending : Int32
  mut waiter : (() -> Unit)?
  mut failure : Error?
}

///|
/// Start `work` as a background task of the group.
pub fn TaskGroup::spawn_bg(
  self : TaskGroup,
  work : async () -> Unit,
  no_wait~ : Bool = false,
  allow_failure~ : Bool = false,
) -> Unit {
  // The no-wait option gets its behavior with the full contract (task group
  // 3 of add-runtime-scheduler). Until then the group waits for the task.
  ignore(no_wait)
  self.pending += 1
  scheduler.spawn(() => {
    work() catch {
      error =>
        if !allow_failure && self.failure is None {
          self.failure = Some(error)
        }
    }
    self.pending -= 1
    if self.pending == 0 && self.waiter is Some(wake) {
      self.waiter = None
      wake()
    }
  })
}

///|
/// Run `body` with a new task group and end after each task of the group.
pub async fn with_task_group(body : async (TaskGroup) -> Unit) -> Unit {
  let group : TaskGroup = { pending: 0, waiter: None, failure: None, }
  body(group)
  // A wait that starts outside a task first runs the ready tasks, with no
  // clock change: work that does not wait needs no driver (EMB-1).
  if group.pending > 0 && !scheduler.is_running() {
    scheduler.drain()
  }
  if group.pending > 0 {
    scheduler.suspend(wake => group.waiter = Some(() => wake(())))
  }
  if group.failure is Some(error) {
    raise error
  }
}

///|
/// Yield: the task continues after each task that is ready now.
pub async fn pause() -> Unit noraise {
  scheduler.pause()
}

///|
/// Wait `millis` milliseconds on the clock of the engine.
pub async fn sleep(millis : Int32) -> Unit noraise {
  scheduler.sleep(millis.to_int64())
}

///|
/// The current time of the engine in milliseconds. A driver supplies it; with
/// no driver it stays at zero.
pub fn now() -> Int64 {
  scheduler.now().to_millis()
}

///|
/// Remove every task and timer of the engine. A driver calls it at the start
/// of a run, so tasks that a failed run left cannot change the run.
pub fn engine_reset() -> Unit {
  scheduler.reset()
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
