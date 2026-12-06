// Task groups on the kernel engine. `with_task_group` ends after its tasks;
// a failure cancels the other tasks; cleanup steps run last.

///|
/// The failure of a wait on a task that a cancellation marked.
pub suberror WaitedTaskAlreadyCancelled

///|
/// How a task ended, or `Running` while it runs.
priv enum TaskResult[X] {
  Running
  Done(X)
  Failed(Error)
  Ended
}

///|
/// One task. `wait` gives its value; `cancel` delivers a cancellation.
struct Task[X] {
  state : TaskState
  mut result : TaskResult[X]
  waiters : WaitList[Unit]
}

///|
/// Start `work` as a task of the engine and call `on_end` after it ends.
fn[X] start_task(work : async () -> X, on_end : () -> Unit) -> Task[X] {
  let state = TaskState::new()
  let task : Task[X] = { state, result: Running, waiters: WaitList::new(), }
  scheduler.spawn(() => {
    current_task.val = Some(state)
    let mut outcome : TaskResult[X] = Ended
    try {
      outcome = @kernel.capture_cancel(() => Done(work()), handler=() => Ended)
    } catch {
      error => outcome = Failed(error)
    }
    current_task.val = None
    task.result = outcome
    task.waiters.wake_all(())
    on_end()
  })
  task
}

///|
/// Deliver a cancellation to the task. It ends at its current or next wait;
/// a task that does not wait runs to its end.
pub fn[X] Task::cancel(self : Task[X]) -> Unit {
  if self.result is Running {
    self.state.deliver_cancel()
  }
}

///|
/// `Some(())` after the task ended.
fn[X] Task::poll_end(self : Task[X]) -> Unit? {
  if self.result is Running {
    None
  } else {
    Some(())
  }
}

///|
/// Raise what the end of the task reports, or give its value. A cancelled
/// task that ran to its end still gives its value: only a cancellation that
/// ended the task raises `WaitedTaskAlreadyCancelled`.
fn[X] Task::ended_value(self : Task[X]) -> X raise {
  match self.result {
    Done(value) => value
    Failed(error) => raise error
    Running | Ended => raise WaitedTaskAlreadyCancelled
  }
}

///|
/// Wait for the task and give its value. When a failure ended the task, the
/// wait raises that failure. On a task that a cancellation marked, the wait
/// raises `WaitedTaskAlreadyCancelled`.
pub async fn[X] Task::wait(self : Task[X]) -> X {
  engine_wait(() => self.poll_end(), wake => self.waiters.add(wake))
  self.ended_value()
}

///|
/// The value of the task when it ended, without a wait.
pub fn[X] Task::try_wait(self : Task[X]) -> X? raise {
  if self.result is Running {
    return None
  }
  Some(self.ended_value())
}

///|
/// A group of tasks. `with_task_group` makes one and ends after its tasks.
struct TaskGroup {
  members : Array[TaskState]
  no_wait_members : Array[TaskState]
  mut done : Int32
  mut failure : Error?
  defers : Array[async () -> Unit]
  end_waiters : WaitList[Unit]
}

///|
/// Deliver a cancellation to every member task.
fn TaskGroup::cancel_members(self : TaskGroup) -> Unit {
  for each in self.members {
    each.deliver_cancel()
  }
}

///|
/// Start `work` as a task of the group. The result names the task. Without
/// `allow_failure`, a failure of the task cancels the other tasks and
/// `with_task_group` raises it. With `no_wait`, the group cancels the task
/// when the other work ends.
pub fn[X] TaskGroup::spawn(
  self : TaskGroup,
  work : async () -> X,
  no_wait~ : Bool = false,
  allow_failure~ : Bool = false,
) -> Task[X] {
  let task = start_task(work, () => {
    self.done += 1
    if self.done == self.members.length() {
      self.end_waiters.wake_all(())
    }
  })
  if !allow_failure {
    task.waiters.add(_ => {
      if task.result is Failed(error) && self.failure is None {
        self.failure = Some(error)
        self.cancel_members()
      }
    })
    |> ignore
  }
  self.members.push(task.state)
  if no_wait {
    self.no_wait_members.push(task.state)
  }
  task
}

///|
/// Start `work` as a background task of the group.
pub fn TaskGroup::spawn_bg(
  self : TaskGroup,
  work : async () -> Unit,
  no_wait~ : Bool = false,
  allow_failure~ : Bool = false,
) -> Unit {
  ignore(self.spawn(work, no_wait~, allow_failure~))
}

///|
/// Add a cleanup step. The steps run after the last task of the group ends,
/// the last added step first.
pub fn TaskGroup::add_defer(self : TaskGroup, step : async () -> Unit) -> Unit {
  self.defers.push(step)
}

///|
/// End the group now: the group cancels every member task. When the calling
/// task is a member, its cancellation arrives at the next wait.
pub async fn TaskGroup::return_immediately(self : TaskGroup) -> Unit {
  self.cancel_members()
  pause()
}

///|
/// Wait until every member task ended.
async fn TaskGroup::wait_members(self : TaskGroup) -> Unit {
  engine_wait(
    () => if self.done == self.members.length() { Some(()) } else { None },
    wake => self.end_waiters.add(wake),
  )
}

///|
/// Run `body` with a new task group and end after each task of the group.
/// When a task fails, the group cancels the other tasks, waits for them and
/// raises the failure. The cleanup steps of `add_defer` run last. A
/// cancellation of the caller cancels the member tasks.
pub async fn with_task_group(body : async (TaskGroup) -> Unit) -> Unit {
  let group : TaskGroup = {
    members: [],
    no_wait_members: [],
    done: 0,
    failure: None,
    defers: [],
    end_waiters: WaitList::new(),
  }
  let mut cancelled = false
  @kernel.capture_cancel(() => body(group), handler=() => {
    cancelled = true
    group.cancel_members()
  }) catch {
    error => {
      if group.failure is None {
        group.failure = Some(error)
      }
      group.cancel_members()
    }
  }
  for each in group.no_wait_members {
    each.deliver_cancel()
  }
  @kernel.capture_cancel(() => group.wait_members(), handler=() => {
    cancelled = true
    group.cancel_members()
    // The group still waits for its tasks; the protection mark stops a
    // second cancellation of this wait.
    protect_from_cancel(() => group.wait_members())
  })
  let mut index = group.defers.length() - 1
  while index >= 0 {
    let step = group.defers[index]
    protect_from_cancel(step) catch {
      error => if group.failure is None { group.failure = Some(error) }
    }
    index -= 1
  }
  if cancelled {
    @kernel.cancel_signal()
  }
  if group.failure is Some(error) {
    raise error
  }
}
