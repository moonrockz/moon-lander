///|
/// Raised when a `WorkerPool::call` cannot be completed by any worker.
#derive(Eq, Debug)
pub(all) suberror WorkerPoolError {
  RestartBudgetExhausted
  Stopping
  TimedOut(String)
  WorkerFailed(String)
  Cancelled
  Overloaded
  Expired(ExpiryPhase)
}

///|
/// A worker lifetime supplied by an adapter. The exit operation must allow
/// concurrent waiters and complete after close or kill. Initialize and call
/// return an error description on transport failure. Domain errors belong in R.
pub struct Session[Q, R] {
  priv initialize : async () -> Result[Unit, String] noraise
  priv invoke : async (CallId, Q) -> Result[R, String] noraise
  priv close : () -> Unit
  priv kill : () -> Unit
  priv wait_exit : async () -> Int32 noraise
  priv probe : (async () -> Result[Unit, String] noraise)?
}

///|
/// Bind protocol and lifetime operations to one newly acquired worker.
pub fn[Q, R] Session::Session(
  initialize~ : async () -> Result[Unit, String] noraise,
  invoke~ : async (CallId, Q) -> Result[R, String] noraise,
  close~ : () -> Unit,
  kill~ : () -> Unit,
  wait_exit~ : async () -> Int32 noraise,
  probe? : async () -> Result[Unit, String] noraise,
) -> Session[Q, R] {
  { initialize, invoke, close, kill, wait_exit, probe, }
}

///|
/// Optional measurements and diagnostics emitted by a slot.
pub(all) enum WorkerEvent {
  Dispatched(Slot, Int64)
  UnexpectedExit(Slot, String)
}

///|
priv struct PendingWorkerCall[Q, R] {
  submitted : Int64
  call_id : CallId
  priority : CallPriority
  request : Q
  item : WorkItem[Q, R]?
  result : Ref[Result[R, WorkerPoolError]?]
  done : @runtime.Cond
}

///|
fn[Q, R] PendingWorkerCall::resolve(
  self : PendingWorkerCall[Q, R],
  outcome : Result[R, WorkerPoolError],
) -> Unit {
  if self.result.val is None {
    if self.item is Some(item) {
      item.finish(outcome)
    }
    self.result.val = Some(outcome)
    self.done.broadcast()
  }
}

///|
priv enum SlotCommand[Q, R] {
  Reserve(ReadyCredit, PendingWorkerCall[Q, R])
  Prepare
  Retire
  Abandoned(CallId)
  Submit(PendingWorkerCall[Q, R])
  Cancel(CallId)
  HandshakeOk(session_gen~ : Int64, session~ : Session[Q, R])
  HandshakeFailed(session_gen~ : Int64, reason~ : String)
  CallReply(session_gen~ : Int64, call_id~ : CallId, reply~ : R)
  CallFailed(
    session_gen~ : Int64,
    call_id~ : CallId,
    reason~ : String,
    timed_out~ : Bool,
  )
  ProcessExited(session_gen~ : Int64, code~ : Int32)
  IdleTick(idle_gen~ : Int64)
  BackoffTick(backoff_gen~ : Int64)
  HeartbeatOk(session_gen~ : Int64)
  HeartbeatMissed(session_gen~ : Int64, reason~ : String)
  Shutdown
}

///|
/// One supervised worker slot running a single serialized event loop driven by
/// `WorkerSupervisor::step`.
priv struct WorkerSlot[Q, R] {
  slot_index : Slot
  spec : WorkerSpec
  driver : async (Slot) -> Result[Session[Q, R], String] noraise
  now : () -> WorkerTime
  observe : (async (WorkerEvent) -> Unit noraise)?
  mut changed : ((WorkerSupervisor, SupervisorEvent?) -> Unit)?
  mut target : @actors.ActorRef[SlotCommand[Q, R]]?
  mut opening : Session[Q, R]?
  pending : Map[CallId, PendingWorkerCall[Q, R]]
  mut session : Session[Q, R]?
  mut spawn_task : @runtime.Task[Unit]?
  mut consumed : Int64
  mut session_gen : Int64
  mut timer : @runtime.Task[Unit]?
  mut timer_gen : Int64
  mut heartbeat_task : @runtime.Task[Unit]?
  mut next_call_id : CallId
  mut stopping : Bool
  stopped_flag : Ref[Bool]
  stopped_cond : @runtime.Cond
}

///|
fn[Q, R] WorkerSlot::WorkerSlot(
  slot_index : Slot,
  spec : WorkerSpec,
  driver : async (Slot) -> Result[Session[Q, R], String] noraise,
  now : () -> WorkerTime,
  observe : (async (WorkerEvent) -> Unit noraise)?,
) -> WorkerSlot[Q, R] {
  {
    slot_index,
    spec,
    driver,
    now,
    observe,
    changed: None,
    target: None,
    opening: None,
    pending: Map([]),
    session: None,
    spawn_task: None,
    consumed: 0L,
    session_gen: 0L,
    timer: None,
    timer_gen: 0L,
    heartbeat_task: None,
    next_call_id: CallId::first(),
    stopping: false,
    stopped_flag: Ref(false),
    stopped_cond: @runtime.Cond(),
  }
}

///|
fn[Q, R] WorkerSlot::push(
  self : WorkerSlot[Q, R],
  cmd : SlotCommand[Q, R],
) -> Unit {
  if self.target is Some(target) {
    ignore(target.try_send(cmd))
  }
}

///|
fn[Q, R] WorkerSlot::fail_pending(
  self : WorkerSlot[Q, R],
  call_id : CallId,
  err : WorkerPoolError,
) -> Unit {
  if self.pending.get(call_id) is Some(call) {
    self.pending.remove(call_id)
    call.resolve(Err(err))
  }
}

///|
fn[Q, R] WorkerSlot::complete_pending(
  self : WorkerSlot[Q, R],
  call_id : CallId,
  reply : R,
) -> Unit {
  if self.pending.get(call_id) is Some(call) {
    self.pending.remove(call_id)
    call.resolve(Ok(reply))
  }
}

///|
/// Gracefully tears down a worker session: closes stdin, waits up to
/// `stop_grace` for normal exit, kills the process if still alive, and awaits
/// final exit so no zombie or orphan process survives.
async fn[Q, R] teardown_session(
  session : Session[Q, R],
  stop_grace_ms : Int32,
) -> Int32 noraise {
  (session.close)()
  let code = @runtime.with_timeout_opt(stop_grace_ms, () => {
    (session.wait_exit)()
  }) catch {
    _ => None
  }
  match code {
    Some(c) => c
    None => {
      (session.kill)()
      (session.wait_exit)()
    }
  }
}

///|
fn[Q, R] WorkerSlot::kill(
  self : WorkerSlot[Q, R],
  group : @runtime.TaskGroup,
) -> Unit {
  if self.session is Some(session) {
    self.session = None
    (session.kill)()
    group.spawn_bg(no_wait=true, () => {
      @runtime.protect_from_cancel(() => ignore((session.wait_exit)()))
    })
  }
}

///|
async fn[Q, R] WorkerSlot::apply_actions(
  self : WorkerSlot[Q, R],
  group : @runtime.TaskGroup,
  next : WorkerSupervisor,
  actions : ReadOnlyArray[SupervisorAction],
) -> Unit noraise {
  for action in actions {
    match action {
      SpawnWorker => {
        self.session_gen += 1L
        let gen = self.session_gen
        let slot_index = self.slot_index
        let driver = self.driver
        let call_timeout_ms = self.spec.call_timeout().to_millis()
        let stop_grace_ms = self.spec.stop_grace().to_millis()
        let task = group.spawn(no_wait=true, () => {
          let mut notified = false
          defer (if !notified {
            self.push(
              HandshakeFailed(
                session_gen=gen,
                reason="worker startup cancelled",
              ),
            )
          })
          let spawned = driver(slot_index)
          match spawned {
            Err(reason) => {
              notified = true
              self.push(HandshakeFailed(session_gen=gen, reason~))
            }
            Ok(session) => {
              let mut handed_off = false
              defer (if !handed_off {
                @runtime.protect_from_cancel(() => {
                  ignore(teardown_session(session, stop_grace_ms))
                })
              })
              let hs : Result[Unit, String] = try {
                let ok = @runtime.with_timeout_opt(call_timeout_ms, () => {
                  (session.initialize)()
                })
                match ok {
                  Some(res) => res
                  None => Err("worker handshake timed out")
                }
              } catch {
                error => Err(@debug.to_string(error))
              }
              match hs {
                Ok(_) => {
                  handed_off = true
                  notified = true
                  self.opening = Some(session)
                  self.push(HandshakeOk(session_gen=gen, session~))
                }
                Err(reason) => {
                  handed_off = true
                  @runtime.protect_from_cancel(() => {
                    ignore(teardown_session(session, stop_grace_ms))
                  })
                  notified = true
                  self.push(HandshakeFailed(session_gen=gen, reason~))
                }
              }
            }
          }
        })
        self.spawn_task = Some(task)
      }
      DispatchCall(call_id~) => {
        guard self.session is Some(session) else {
          self.push(
            CallFailed(
              session_gen=self.session_gen,
              call_id~,
              reason="worker session unavailable",
              timed_out=false,
            ),
          )
          continue
        }
        guard self.pending.get(call_id) is Some(call) else { continue }
        if self.observe is Some(report) {
          report(Dispatched(self.slot_index, @runtime.now() - call.submitted))
        }
        let gen = self.session_gen
        let timeout = self.spec.call_timeout().to_millis()
        group.spawn_bg(no_wait=true, () => {
          let timeout_ms = match call.item {
            None => timeout
            Some(item) => {
              guard !self.stopping && item.begin(timeout) is Some(remaining) else {
                self.push(Abandoned(call_id))
                return
              }
              if item.recipients.length() > 1 {
                item.expire_shared = Some(() => {
                  self.push(
                    CallFailed(
                      session_gen=gen,
                      call_id~,
                      reason="last shared request expired",
                      timed_out=true,
                    ),
                  )
                })
              }
              (item.dispatched)(self.slot_index)
              remaining
            }
          }
          let outcome = @runtime.with_timeout_opt(timeout_ms, () => {
            (session.invoke)(call_id, call.request)
          }) catch {
            error => Some(Err(@debug.to_string(error)))
          }
          match outcome {
            Some(Ok(reply)) =>
              self.push(CallReply(session_gen=gen, call_id~, reply~))
            Some(Err(reason)) =>
              self.push(
                CallFailed(session_gen=gen, call_id~, reason~, timed_out=false),
              )
            None =>
              self.push(
                CallFailed(
                  session_gen=gen,
                  call_id~,
                  reason="exceeded \{timeout_ms} ms call timeout",
                  timed_out=true,
                ),
              )
          }
        })
      }
      FailCall(call_id~, reason~) =>
        self.fail_pending(call_id, WorkerFailed(reason))
      FailRestartBudgetExhausted(call_id~) =>
        self.fail_pending(call_id, RestartBudgetExhausted)
      FailStopping(call_id~) => self.fail_pending(call_id, Stopping)
      CloseWorkerInput =>
        match self.session {
          Some(session) => {
            self.session = None
            let gen = self.session_gen
            let grace_ms = self.spec.stop_grace().to_millis()
            group.spawn_bg(no_wait=true, () => {
              let code = @runtime.protect_from_cancel(() => {
                teardown_session(session, grace_ms)
              })
              self.push(ProcessExited(session_gen=gen, code~))
            })
          }
          None =>
            if self.spawn_task is Some(task) {
              task.cancel()
            } else {
              let gen = self.session_gen
              self.push(ProcessExited(session_gen=gen, code=0))
            }
        }
      KillWorker => self.kill(group)
      RecordUnexpectedExit(reason~) =>
        if self.observe is Some(report) {
          report(UnexpectedExit(self.slot_index, reason))
        }
      ScheduleBackoffRetry(..) | ScheduleIdleCheck(..) => ()
    }
  }
  // Optional heartbeat probe runs only while Ready when both spec and session
  // opt in. Busy workers are bounded by call_timeout / deadline, never probes.
  match (next.state(), self.spec.heartbeat(), self.session) {
    (Ready(..), Some(hb), Some(session)) if session.probe is Some(probe) =>
      if self.heartbeat_task is None {
        let gen = self.session_gen
        let interval_ms = hb.interval().to_millis()
        self.heartbeat_task = Some(
          group.spawn(no_wait=true, () => {
            while !self.stopping && self.session_gen == gen {
              @runtime.sleep(interval_ms)
              if self.stopping || self.session_gen != gen {
                break
              }
              let outcome = @runtime.with_timeout_opt(interval_ms, () => probe()) catch {
                err => Some(Err(@debug.to_string(err)))
              }
              if self.stopping || self.session_gen != gen {
                break
              }
              match outcome {
                Some(Ok(_)) => self.push(HeartbeatOk(session_gen=gen))
                Some(Err(reason)) =>
                  self.push(HeartbeatMissed(session_gen=gen, reason~))
                None =>
                  self.push(
                    HeartbeatMissed(
                      session_gen=gen,
                      reason="heartbeat probe timed out after \{interval_ms} ms",
                    ),
                  )
              }
            }
          }),
        )
      }
    _ =>
      if self.heartbeat_task is Some(task) {
        task.cancel()
        self.heartbeat_task = None
      }
  }
  // Only one deadline is live per slot. Replacing it releases the old
  // sleeper immediately, including on a busy stream of short calls.
  if self.timer is Some(timer) {
    timer.cancel()
    self.timer = None
  }
  self.timer_gen += 1L
  let (deadline, cmd) = match next.state() {
    Ready(idle_since~) =>
      (
        add_millis(idle_since, self.spec.idle_timeout().to_millis().to_int64()),
        SlotCommand::IdleTick(idle_gen=self.timer_gen),
      )
    Backoff(until~) if !next.queue().is_empty() =>
      (until, SlotCommand::BackoffTick(backoff_gen=self.timer_gen))
    _ => return
  }
  let remaining = deadline.to_int64() - (self.now)().to_int64()
  let delay = if remaining <= 0L {
    1
  } else if remaining > 2147483647L {
    2147483647
  } else {
    remaining.to_int()
  }
  self.timer = Some(
    group.spawn(no_wait=true, () => {
      @runtime.sleep(delay)
      self.push(cmd)
    }),
  )
}

///|
async fn[Q, R] WorkerSlot::run(self : WorkerSlot[Q, R]) -> Unit {
  let grace_ms = self.spec.stop_grace().to_millis()
  defer (@runtime.protect_from_cancel(() => {
    self.stopping = true
    // A handshake can finish immediately before cancellation. The event
    // then owns the session, even if the slot never saw it.
    self.target = None
    if self.opening is Some(session) {
      self.opening = None
      ignore(teardown_session(session, grace_ms))
    }
    if self.spawn_task is Some(task) {
      self.spawn_task = None
      task.cancel()
    }
    if self.heartbeat_task is Some(task) {
      self.heartbeat_task = None
      task.cancel()
    }
    if self.session is Some(session) {
      self.session = None
      ignore(teardown_session(session, grace_ms))
    }
    for entry in self.pending {
      entry.1.resolve(Err(Stopping))
    }
    self.pending.clear()
    self.changed = None
    self.stopped_flag.val = true
    self.stopped_cond.broadcast()
  }) catch {
    _ => {
      self.stopped_flag.val = true
      self.stopped_cond.broadcast()
    }
  })
  @runtime.with_task_group(group => {
    @actors.scope(scope => {
      // Control messages include exit and shutdown acknowledgements. They
      // must never compete for the last space in a bounded work queue.
      let actor = scope.start(
        WorkerSupervisor(spec=self.spec),
        mailbox=Unbounded,
        (supervisor, cmd) => self.handle(supervisor, group, cmd),
      )
      self.target = Some(actor.to_ref())
      if self.changed is Some(report) {
        report(WorkerSupervisor(spec=self.spec), None)
      }
      self.stopped_cond.broadcast()
      if self.stopping {
        self.push(Shutdown)
      }
      actor.join()
    })
  })
}

///|
/// Only the supervisor actor runs this transition and applies its actions.
async fn[Q, R] WorkerSlot::handle(
  self : WorkerSlot[Q, R],
  supervisor : WorkerSupervisor,
  group : @runtime.TaskGroup,
  cmd : SlotCommand[Q, R],
) -> @actors.Next[WorkerSupervisor] noraise {
  let now = (self.now)()
  let event : SupervisorEvent = match cmd {
    Prepare => {
      let next = supervisor.prepare(now)
      if next is Some(starting) {
        self.apply_actions(group, starting, [SpawnWorker])
        if self.changed is Some(report) {
          report(starting, None)
        }
        return Continue(starting)
      }
      if self.changed is Some(report) {
        report(supervisor, None)
      }
      return Continue(supervisor)
    }
    Retire => {
      if supervisor.state() is Ready(..) && self.pending.is_empty() {
        let retiring = { ..supervisor, state: IdleRetiring, }
        self.apply_actions(group, retiring, [CloseWorkerInput])
        if self.changed is Some(report) {
          report(retiring, None)
        }
        return Continue(retiring)
      }
      if self.changed is Some(report) {
        report(supervisor, None)
      }
      return Continue(supervisor)
    }
    Abandoned(id) => {
      self.fail_pending(id, Cancelled)
      CallFinished(call_id=id, now~)
    }
    Submit(call) =>
      CallArrived(call_id=call.call_id, priority=call.priority, now~)
    Reserve(credit, call) => {
      if credit.order <= self.consumed || !self.pending.contains(call.call_id) {
        return Continue(supervisor)
      }
      let valid = credit.valid(self.slot_index, self.session_gen, self.consumed)
      self.consumed = credit.order
      if !valid || !(supervisor.state() is Ready(..) && self.session is Some(_)) {
        // A definite refusal leaves the original queue entry in place.
        self.pending.remove(call.call_id)
        if call.item is Some(item) {
          item.reserved = false
        }
        if self.changed is Some(report) {
          report(supervisor, None)
        }
        return Continue(supervisor)
      }
      CallArrived(call_id=call.call_id, priority=call.priority, now~)
    }
    Cancel(call_id) => {
      let active = match supervisor.state() {
        Busy(active_call~, ..) => active_call == call_id
        ShuttingDown(active_call=Some(id)) => id == call_id
        _ => false
      }
      if active {
        return Continue(supervisor)
      }
      self.fail_pending(call_id, Cancelled)
      CancelQueued(call_id~)
    }
    HandshakeOk(session_gen~, session~) => {
      self.opening = None
      if session_gen == self.session_gen {
        self.spawn_task = None
      }
      guard session_gen == self.session_gen && supervisor.state() is Starting else {
        let grace_ms = self.spec.stop_grace().to_millis()
        group.spawn_bg(no_wait=true, () => {
          let code = @runtime.protect_from_cancel(() => {
            teardown_session(session, grace_ms)
          })
          self.push(ProcessExited(session_gen~, code~))
        })
        return Continue(supervisor)
      }
      self.session = Some(session)
      group.spawn_bg(no_wait=true, () => {
        let code = (session.wait_exit)()
        self.push(ProcessExited(session_gen~, code~))
      })
      HandshakeOk(now~)
    }
    HandshakeFailed(session_gen~, reason~) => {
      guard session_gen == self.session_gen else { return Continue(supervisor) }
      self.spawn_task = None
      if supervisor.state() is ShuttingDown(..) {
        ChildExitedOrKilled(now~)
      } else {
        SpawnOrHandshakeFailed(reason~, now~)
      }
    }
    CallReply(session_gen~, call_id~, reply~) => {
      guard session_gen == self.session_gen else { return Continue(supervisor) }
      self.complete_pending(call_id, reply)
      if self.session is None && supervisor.state() is Busy(..) {
        FinalReply(call_id~, now~)
      } else {
        CallFinished(call_id~, now~)
      }
    }
    CallFailed(session_gen~, call_id~, reason~, timed_out~) => {
      // A shared deadline and the transport may settle on the same turn.
      guard session_gen == self.session_gen && self.pending.contains(call_id) else {
        return Continue(supervisor)
      }
      if timed_out {
        self.fail_pending(call_id, TimedOut(reason))
      } else {
        self.fail_pending(call_id, WorkerFailed(reason))
        self.kill(group)
      }
      WorkerCrashedOrTimedOut(reason~, timed_out~, now~)
    }
    ProcessExited(session_gen~, code~) => {
      guard session_gen == self.session_gen else { return Continue(supervisor) }
      self.session = None
      match supervisor.state() {
        Ready(..) =>
          WorkerExitedUnexpectedly(
            reason="worker exited with status \{code}",
            now~,
          )
        IdleRetiring | ShuttingDown(..) => ChildExitedOrKilled(now~)
        // The in-flight read may still have a buffered reply. Its result
        // or deadline settles that call, even when exit arrived first.
        _ => return Continue(supervisor)
      }
    }
    IdleTick(idle_gen~) if idle_gen == self.timer_gen => {
      if !self.pending.is_empty() {
        return Continue(supervisor)
      }
      IdleExpired(now~)
    }
    BackoffTick(backoff_gen~) if backoff_gen == self.timer_gen =>
      BackoffElapsed(now~)
    IdleTick(..) | BackoffTick(..) => return Continue(supervisor)
    HeartbeatOk(session_gen~) if session_gen == self.session_gen => HeartbeatOk
    HeartbeatMissed(session_gen~, reason~) if session_gen == self.session_gen =>
      HeartbeatMissed(reason~, now~)
    HeartbeatOk(..) | HeartbeatMissed(..) => return Continue(supervisor)
    Shutdown => StopRequested(now~)
  }
  let (next, actions) = supervisor.step(event)
  self.apply_actions(group, next, actions)
  if self.changed is Some(report) {
    report(next, Some(event))
  }
  if next.state() is Stopped {
    Stop
  } else {
    Continue(next)
  }
}

///|
/// One supervisor actor per slot. Each slot owns at most one active call.
pub struct WorkerPool[Q, R] {
  priv selector : Selector[Q]
  priv slots : ReadOnlyArray[WorkerSlot[Q, R]]
}

///|
/// Start supervisor tasks. The launcher must attach each task to the
/// caller's scope, propagate errors and join the tasks at scope exit.
/// No session is acquired until the first request for its slot.
pub fn[Q, R] WorkerPool::start(
  launch~ : (async () -> Unit) -> Unit,
  driver~ : async (Slot) -> Result[Session[Q, R], String] noraise,
  size~ : PoolSize = PoolSize::default(),
  routing~ : Routing[Q] = RoundRobin,
  spec~ : WorkerSpec = WorkerSpec::default(),
  now~ : () -> WorkerTime = () => WorkerTime(@runtime.now()),
  observe? : async (WorkerEvent) -> Unit noraise,
) -> WorkerPool[Q, R] {
  let slots = Array::makei(size.to_int(), index => {
    let slot = WorkerSlot({ index, }, spec, driver, now, observe)
    launch(() => slot.run())
    slot
  })
  {
    selector: { routing, size, cursor: 0, },
    slots: ReadOnlyArray::from_array(slots),
  }
}

///|
/// Submit once and wait for the result. Cancellation removes queued work.
/// Active calls can finish and are never replayed after failure.
pub async fn[Q, R] WorkerPool::call(
  self : WorkerPool[Q, R],
  priority : CallPriority,
  request : Q,
) -> R raise WorkerPoolError {
  let slot = self.slots[self.selector.select(request).index]
  while slot.target is None && !slot.stopping {
    slot.stopped_cond.wait()
  }
  guard !slot.stopping && slot.target is Some(target) else { raise Stopping }
  let call_id = slot.next_call_id
  slot.next_call_id = call_id.next()
  let pending : PendingWorkerCall[Q, R] = {
    submitted: if slot.observe is Some(_) {
      @runtime.now()
    } else {
      0L
    },
    call_id,
    priority,
    request,
    item: None,
    result: Ref(None),
    done: @runtime.Cond(),
  }
  guard target.try_send(Submit(pending)) is Accepted else { raise Stopping }
  slot.pending[call_id] = pending
  defer (if pending.result.val is None { slot.push(Cancel(call_id)) })
  while pending.result.val is None {
    pending.done.wait()
  }
  match pending.result.val {
    Some(Ok(reply)) => reply
    Some(Err(err)) => raise err
    None => raise Cancelled
  }
}

///|
/// Seal every slot before waiting for any one of them. Safe to repeat.
pub async fn[Q, R] WorkerPool::shutdown(
  self : WorkerPool[Q, R],
) -> Unit noraise {
  for slot in self.slots {
    if !slot.stopping {
      slot.stopping = true
      slot.push(Shutdown)
    }
  }
  for slot in self.slots {
    while !slot.stopped_flag.val {
      slot.stopped_cond.wait()
    }
  }
}
