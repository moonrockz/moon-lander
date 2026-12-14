///|
priv enum MembershipState {
  Outside
  Joining
  Member
  Leaving
}

///|
priv struct MemberSlot[Q, R] {
  worker : WorkerSlot[Q, R]
  mut state : MembershipState
  mut supervisor : WorkerSupervisor
  mut warming : Bool
  mut idle : WorkerTime
  mut current : WorkItem[Q, R]?
  mut credit : ReadyCredit?
}

///|
/// A bounded pool of lazy sessions. Its control actor serializes membership
/// changes and independent reservations. Callers and slots share the same
/// cooperative scheduler. The queue and permit operations never suspend.
pub struct ManagedPool[Q, R] {
  priv members : Array[MemberSlot[Q, R]]
  priv sizing : PoolSizing
  priv dispatch : DispatchPolicy[Q]
  priv gate : AdmissionGate
  priv coalesce : ((Q, Q) -> Bool)?
  priv measure : ((PoolMetrics) -> Unit)?
  priv queue : Array[WorkItem[Q, R]]
  priv stopped : @runtime.Cond
  priv mut ids : Array[Slot]
  priv mut target : @actors.ActorRef[Unit]?
  priv mut notified : Bool
  priv mut stopping : Bool
  priv mut joined : Bool
  priv mut revision : Int64
  priv mut sequence : Int64
  priv mut resized : WorkerTime?
  priv mut timer : @runtime.Task[Unit]?
}

///|
/// Launch the controller in the caller's scope. As with WorkerPool, launch
/// must propagate failures and join its child before leaving the scope.
/// The optional clock controls session backoff. Deadlines use runtime time.
pub fn[Q, R] ManagedPool::start(
  launch~ : (async () -> Unit) -> Unit,
  driver~ : async (Slot) -> Result[Session[Q, R], String] noraise,
  sizing~ : PoolSizing,
  dispatch~ : DispatchPolicy[Q],
  limits~ : QueueLimits,
  spec~ : WorkerSpec = WorkerSpec::default(),
  now~ : () -> WorkerTime = () => WorkerTime(@runtime.now()),
  observe? : async (WorkerEvent) -> Unit noraise,
  coalesce? : (Q, Q) -> Bool,
  measure? : (PoolMetrics) -> Unit,
) -> ManagedPool[Q, R] {
  let count = sizing.minimum().to_int()
  let pool : ManagedPool[Q, R] = {
    sizing,
    dispatch,
    gate: AdmissionGate(limits),
    coalesce,
    measure,
    members: Array::makei(sizing.maximum().to_int(), index => {
      worker: WorkerSlot({ index, }, spec, driver, now, observe),
      state: if index < count {
        Member
      } else {
        Outside
      },
      supervisor: WorkerSupervisor(spec~),
      warming: false,
      idle: WorkerTime(@runtime.now()),
      credit: None,
      current: None,
    }),
    ids: Array::makei(count, index => { index, }),
    queue: [],
    stopped: @runtime.Cond(),
    target: None,
    notified: false,
    stopping: false,
    joined: false,
    revision: 0L,
    sequence: 0L,
    resized: None,
    timer: None,
  }
  launch(() => pool.run())
  pool
}

///|
/// Count only published, unreserved credits. A joining session can be
/// live without being eligible to handle a request.
pub fn[Q, R] ManagedPool::metrics(self : ManagedPool[Q, R]) -> PoolMetrics {
  let mut ready = 0
  let mut live = 0
  for lane in self.members {
    if lane.worker.session is Some(_) {
      live += 1
      if lane.state is Member && lane.credit is Some(_) {
        ready += 1
      }
    }
  }
  {
    ready,
    live,
    slots: self.ids.length(),
    pending: self.gate.pending(),
    waiting: self.gate.waiting(),
    revision: self.revision,
    reason: Snapshot,
  }
}

///|
fn[Q, R] ManagedPool::emit(
  self : ManagedPool[Q, R],
  reason : PoolEvent,
) -> Unit {
  if self.measure is Some(report) {
    report({ ..self.metrics(), reason, })
  }
}

///|
fn[Q, R] ManagedPool::wake(self : ManagedPool[Q, R]) -> Unit {
  if !self.notified && self.target is Some(target) {
    self.notified = target.try_send(()) is Accepted
  }
}

///|
fn[Q, R] ManagedPool::owner(self : ManagedPool[Q, R], request : Q) -> Slot? {
  match self.dispatch {
    FirstAvailable => None
    Keyed(hash, _) =>
      Some(
        match self.sizing {
          Fixed(size) => size.slot(hash(request))
          Elastic(_) => select_member(hash(request), self.ids[0], self.ids[1:])
        },
      )
  }
}

///|
fn[Q, R] ManagedPool::enqueue(
  self : ManagedPool[Q, R],
  request : Q,
  priority : CallPriority,
  submitted : Int64,
  recipient : Recipient[R],
) -> WorkItem[Q, R] {
  let owner = self.owner(request)
  if self.coalesce is Some(equal) {
    for item in self.queue {
      if !item.finished &&
        item.started is None &&
        item.priority == priority &&
        item.owner == owner &&
        equal(item.request, request) {
        if self.dispatch is Keyed(_, same) && !same(item.request, request) {
          continue
        }
        item.prune()
        if !item.recipients.is_empty() {
          item.recipients.push(recipient)
          return item
        }
      }
    }
  }
  let item : WorkItem[Q, R] = {
    request,
    priority,
    submitted,
    owner,
    recipients: [recipient],
    started: None,
    expire_shared: None,
    finished: false,
    reserved: false,
    dispatched: slot => {
      self.emit(Dispatched(slot))
      self.wake()
    },
  }
  let direct = self.queue.is_empty() && owner is Some(_)
  self.queue.push(item)
  if direct {
    self.offer(item)
  }
  self.wake()
  item
}

///|
/// Admit one caller before enqueuing any work. A request deadline includes
/// admission, initialization, queueing and execution. By default (`NoRetry`)
/// never replay an invocation; opt-in `Idempotent` retries stay bounded by the
/// retry budget and remaining absolute deadline.
pub async fn[Q, R] ManagedPool::call(
  self : ManagedPool[Q, R],
  priority : CallPriority,
  request : Q,
  admission~ : AdmissionPolicy = Reject,
  deadline? : Deadline,
  retry~ : RetryPolicy = NoRetry,
) -> R raise WorkerPoolError {
  match retry {
    NoRetry => self.call_once(priority, request, admission, deadline)
    Idempotent(budget, retryable) => {
      let mut retries_used = 0
      for ;; {
        let outcome : Result[R, WorkerPoolError] = Ok(
          self.call_once(priority, request, admission, deadline),
        ) catch {
          err => Err(err)
        }
        match outcome {
          Ok(reply) => return reply
          Err(err) => {
            if self.stopping || @runtime.is_being_cancelled() {
              raise err
            }
            if err is (Stopping | Cancelled | Expired(_)) {
              raise err
            }
            if !retryable(err) || retries_used >= budget.max_retries() {
              raise err
            }
            let delay_ms = budget.delay_for(retries_used).to_millis()
            if deadline is Some(limit) {
              let remaining = limit.remaining_ms()
              if remaining <= 0 || delay_ms >= remaining {
                self.emit(DeadlineExpired(Queued))
                raise Expired(Queued)
              }
            }
            ignore(
              @runtime.with_timeout_opt(delay_ms, () => {
                while !self.stopping {
                  self.stopped.wait()
                }
              }) catch {
                _ => raise Cancelled
              },
            )
            if self.stopping {
              raise Stopping
            }
            if @runtime.is_being_cancelled() {
              raise Cancelled
            }
            if deadline is Some(limit) && limit.expired() {
              self.emit(DeadlineExpired(Queued))
              raise Expired(Queued)
            }
            retries_used += 1
          }
        }
      }
    }
  }
}

///|
async fn[Q, R] ManagedPool::call_once(
  self : ManagedPool[Q, R],
  priority : CallPriority,
  request : Q,
  admission : AdmissionPolicy,
  deadline : Deadline?,
) -> R raise WorkerPoolError {
  let submitted = @runtime.now()
  let permit = self.gate.acquire(admission, deadline) catch {
    Expired(phase) => {
      self.emit(DeadlineExpired(phase))
      raise Expired(phase)
    }
    Overloaded => {
      self.emit(Rejected)
      raise Overloaded
    }
    error => raise error
  }
  let recipient : Recipient[R] = {
    permit,
    deadline,
    done: @runtime.Cond(),
    result: None,
  }
  let item = self.enqueue(request, priority, submitted, recipient)
  defer (if recipient.result is None {
    recipient.settle(Err(Cancelled))
    self.wake()
  })
  self.emit(Submitted)
  match deadline {
    None => recipient.wait()
    Some(limit) => {
      let remaining = limit.remaining_ms()
      if remaining > 0 {
        ignore(
          @runtime.with_timeout_opt(remaining, () => recipient.wait()) catch {
            _ => raise Cancelled
          },
        )
      }
      if recipient.result is None {
        recipient.settle(
          Err(Expired(if item.started is None { Queued } else { Execution })),
        )
        // The initial transport timeout was chosen for the longest
        // budget. That reader may have cancelled during execution.
        if item.expire_shared is Some(expire) &&
          item.recipients.all(reader => reader.result is Some(_)) {
          expire()
        }
        self.wake()
      }
    }
  }
  match recipient.result {
    Some(Ok(reply)) => reply
    Some(Err(Expired(phase))) => {
      self.emit(DeadlineExpired(phase))
      raise Expired(phase)
    }
    Some(Err(error)) => raise error
    None => raise Cancelled
  }
}

///|
fn[Q, R] ManagedPool::seal(self : ManagedPool[Q, R]) -> Unit {
  if self.stopping {
    return
  }
  self.stopping = true
  self.gate.close()
  self.stopped.broadcast()
  for item in self.queue {
    if item.started is None {
      item.finish(Err(Stopping))
    }
  }
  self.queue.clear()
  for lane in self.members {
    lane.credit = None
    lane.worker.stopping = true
    lane.worker.push(Shutdown)
  }
  self.emit(Stop)
  self.wake()
}

///|
/// Close admission and join every slot including pending starts and exits.
pub async fn[Q, R] ManagedPool::shutdown(
  self : ManagedPool[Q, R],
) -> Unit noraise {
  self.seal()
  while !self.joined {
    self.stopped.wait()
  }
}

///|
async fn[Q, R] ManagedPool::run(self : ManagedPool[Q, R]) -> Unit {
  defer {
    self.target = None
    self.timer = None
    self.seal()
    for lane in self.members {
      lane.worker.changed = None
      if lane.current is Some(item) {
        item.finish(Err(Stopping))
        lane.current = None
      }
    }
    self.joined = true
    self.stopped.broadcast()
  }
  @runtime.with_task_group(group => {
    @actors.scope(scope => {
      let actor = scope.start((), mailbox=Unbounded, (_, _ : Unit) => {
        self.notified = false
        if self.stopping {
          Stop
        } else {
          self.reconcile(group)
          Continue(())
        }
      })
      self.target = Some(actor.to_ref())
      self.wake()
      actor.join()
      for lane in self.members {
        let worker = lane.worker
        if worker.changed is Some(_) {
          while !worker.stopped_flag.val {
            worker.stopped_cond.wait()
          }
        }
      }
    })
  })
}

///|
/// A slot reports once per serialized transition, after checking the session
/// generation. Repeated Ready reports cannot manufacture a second credit.
fn[Q, R] ManagedPool::changed(
  self : ManagedPool[Q, R],
  lane : MemberSlot[Q, R],
  supervisor : WorkerSupervisor,
  event : SupervisorEvent?,
) -> Unit {
  let id = lane.worker.slot_index
  lane.supervisor = supervisor
  lane.warming = false
  if lane.current is Some(item) && (item.finished || !item.reserved) {
    lane.current = None
    lane.idle = WorkerTime(@runtime.now())
    if item.started is Some(started) {
      self.emit(Completed(id, @runtime.now() - started))
    }
  }
  if self.stopping {
    return
  }
  let state = supervisor.state()
  if state is Ready(..) &&
    lane.current is None &&
    lane.worker.session is Some(_) {
    if lane.credit is None {
      self.sequence += 1L
      lane.credit = Some({
        slot: id,
        generation: lane.worker.session_gen,
        order: self.sequence,
      })
      lane.idle = WorkerTime(@runtime.now())
    }
  } else {
    lane.credit = None
  }
  if lane.state is Leaving && !(state is IdleRetiring) {
    lane.state = Outside
  }
  if event is Some(SpawnOrHandshakeFailed(reason~, ..)) {
    if lane.state is Joining {
      lane.state = Outside
      self.resized = Some(WorkerTime(@runtime.now()))
    } else {
      let failed = if state is Escalated {
        WorkerPoolError::RestartBudgetExhausted
      } else {
        WorkerFailed(reason)
      }
      if self.dispatch is FirstAvailable && state is Idle {
        // A temporary session has no backoff or retry. Each failed cold
        // start accounts for one independent job, never another slot's work.
        for priority in [CallPriority::Interactive, Batch] {
          if self.queue
            .iter()
            .find_first(item => {
              !item.reserved && !item.finished && item.priority == priority
            })
            is Some(item) {
            item.finish(Err(failed))
            break
          }
        }
      } else {
        self.fail_waiting(id, failed)
      }
    }
    self.emit(StartupFailed(id))
  }
  if event is Some(WorkerCrashedOrTimedOut(reason~, ..)) && state is Idle {
    self.fail_waiting(id, WorkerFailed(reason))
  }
  self.wake()
}

///|
fn[Q, R] ManagedPool::fail_waiting(
  self : ManagedPool[Q, R],
  id : Slot,
  error : WorkerPoolError,
) -> Unit {
  for item in self.queue {
    if !item.reserved &&
      (item.owner == Some(id) || (item.owner is None && self.ids.length() == 1)) {
      item.finish(Err(error))
    }
  }
}

///|
/// Reserve the oldest available offer or the only permitted keyed owner.
/// A key remapped during execution remains fenced by its previous reservation.
fn[Q, R] ManagedPool::offer(
  self : ManagedPool[Q, R],
  item : WorkItem[Q, R],
) -> Unit {
  let lane = match (self.dispatch, item.owner) {
    (Keyed(_, same), Some(id)) => {
      let owner = self.members[id.index]
      guard owner.credit is Some(_) else { return }
      if self.revision > 0L {
        for other in self.members {
          if other.current is Some(active) && same(active.request, item.request) {
            return
          }
        }
      }
      owner
    }
    (FirstAvailable, _) => {
      let mut choice = None
      let mut oldest = 0L
      for id in self.ids {
        let candidate = self.members[id.index]
        if candidate.credit is Some(credit) &&
          candidate.worker.session is Some(_) &&
          (choice is None || credit.order < oldest) {
          oldest = credit.order
          choice = Some(candidate)
        }
      }
      guard choice is Some(chosen) else { return }
      chosen
    }
    _ => return
  }
  let slot = lane.worker
  guard lane.credit is Some(credit) &&
    slot.session is Some(_) &&
    slot.target is Some(target) else {
    return
  }
  let call_id = slot.next_call_id
  slot.next_call_id = call_id.next()
  let pending : PendingWorkerCall[Q, R] = {
    submitted: item.submitted,
    call_id,
    priority: item.priority,
    request: item.request,
    item: Some(item),
    result: Ref(None),
    done: @runtime.Cond(),
  }
  lane.credit = None
  guard target.try_send(Reserve(credit, pending)) is Accepted else {
    item.finish(Err(Stopping))
    return
  }
  lane.current = Some(item)
  item.reserved = true
  slot.pending[call_id] = pending
}
