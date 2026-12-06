// Task groups on the kernel engine. `with_task_group` runs its body as a
// member task and ends after every member; a failure cancels the other
// members; cleanup steps run last.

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
/// Start `work` as a task of the engine. After it ends, `on_end` gets its
/// failure, or `None` after a value or a cancellation.
fn[X] start_task(work : async () -> X, on_end : (Error?) -> Unit) -> Task[X] {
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
    on_end(if outcome is Failed(error) { Some(error) } else { None })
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
/// How a group ends: like the group state of `moonbitlang/core/async`.
priv enum GroupState {
  GroupRunning
  GroupDone
  GroupFailed(Error)
  GroupCancelled
}

///|
/// A group of tasks. `with_task_group` makes one, runs its body as a member
/// task and ends after every member.
struct TaskGroup {
  members : Array[TaskState]
  /// The members without `no_wait` that still run.
  mut waiting : Int32
  /// The members that still run.
  mut live : Int32
  mut state : GroupState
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
/// The bookkeeping after one member ended, in the order of the core task
/// group: a failure ends the group first, then the last waited member closes
/// it, and the last live member wakes the caller.
fn TaskGroup::member_ended(
  self : TaskGroup,
  failure : Error?,
  no_wait~ : Bool,
  allow_failure~ : Bool,
) -> Unit {
  if failure is Some(error) && !allow_failure {
    if self.state is GroupRunning {
      self.cancel_members()
    }
    self.state = GroupFailed(error)
  }
  if !no_wait {
    self.waiting -= 1
    if self.waiting == 0 && self.state is GroupRunning {
      self.cancel_members()
      self.state = GroupDone
    }
  }
  self.live -= 1
  if self.live == 0 {
    self.end_waiters.wake_all(())
  }
}

///|
/// Start `work` as a task of the group. The result names the task. Without
/// `allow_failure`, a failure of the task cancels the other tasks and
/// `with_task_group` raises it. With `no_wait`, the group cancels the task
/// when the waited work ends.
pub fn[X] TaskGroup::spawn(
  self : TaskGroup,
  work : async () -> X,
  no_wait~ : Bool = false,
  allow_failure~ : Bool = false,
) -> Task[X] {
  if !no_wait {
    self.waiting += 1
  }
  self.live += 1
  let task = start_task(work, failure => {
    self.member_ended(failure, no_wait~, allow_failure~)
  })
  self.members.push(task.state)
  if !(self.state is GroupRunning) {
    // The group already ends; the task starts cancelled, like a spawn on a
    // cancelled core group.
    task.cancel()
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
/// End the group now: the group ends as complete and cancels every member
/// task, also the calling task when it is a member. A caller that a
/// cancellation marked does not return: the call raises the cancellation.
pub async fn TaskGroup::return_immediately(self : TaskGroup) -> Unit noraise {
  if self.state is GroupRunning {
    self.state = GroupDone
    self.cancel_members()
  }
  if active_task() is Some(state) && state.cancelled && state.protection == 0 {
    @kernel.cancel_signal()
  }
}

///|
/// Wait until every member task ended.
async fn TaskGroup::wait_members(self : TaskGroup) -> Unit noraise {
  engine_wait(() => if self.live == 0 { Some(()) } else { None }, wake => {
    self.end_waiters.add(wake)
  })
}

///|
/// Run `body` as a member task of a new group and end after each task of
/// the group. When a task fails, the group cancels the other tasks, waits
/// for them and raises the failure. The cleanup steps of `add_defer` run
/// last. A cancellation of the caller cancels the member tasks.
pub async fn with_task_group(body : async (TaskGroup) -> Unit) -> Unit {
  let group : TaskGroup = {
    members: [],
    waiting: 0,
    live: 0,
    state: GroupRunning,
    defers: [],
    end_waiters: WaitList::new(),
  }
  group.spawn_bg(() => body(group))
  @kernel.capture_cancel(() => group.wait_members(), handler=() => {
    if group.state is GroupRunning {
      group.state = GroupCancelled
    }
    group.cancel_members()
    // The group still waits for its tasks; the protection mark stops a
    // second cancellation of this wait.
    protect_from_cancel(() => group.wait_members())
  })
  let mut index = group.defers.length() - 1
  while index >= 0 {
    let step = group.defers[index]
    protect_from_cancel(step) catch {
      error => group.state = GroupFailed(error)
    }
    index -= 1
  }
  match group.state {
    GroupDone => ()
    GroupFailed(error) => raise error
    GroupCancelled => @kernel.cancel_signal()
    GroupRunning => panic()
  }
}
