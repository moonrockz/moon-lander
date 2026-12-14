///|
/// State of one supervised child worker slot.
#derive(Eq, Debug)
pub(all) enum SupervisorState {
  /// No child process is running.
  Idle
  /// A child process is spawning and completing initialization.
  Starting
  /// A child process is ready for work and has been idle since `idle_since`.
  Ready(idle_since~ : WorkerTime)
  /// A child process is executing `active_call`.
  Busy(active_call~ : CallId, started_at~ : WorkerTime)
  /// Waiting until `until` before spawning a replacement child process.
  Backoff(until~ : WorkerTime)
  /// Restart budget is exhausted inside the current sliding window.
  Escalated
  /// Retiring a quiet `Ready` child process after its idle timeout elapsed
  /// (never carries an active call).
  IdleRetiring
  /// Shutting down the child process on pool shutdown (optionally aborting an
  /// in-flight `active_call`).
  ShuttingDown(active_call~ : CallId?)
  /// Terminal state after pool shutdown completes.
  Stopped
}

///|
/// Input event delivered to `WorkerSupervisor::step`.
#derive(Eq, Debug)
pub(all) enum SupervisorEvent {
  /// A new call arrived for this worker slot.
  CallArrived(call_id~ : CallId, priority~ : CallPriority, now~ : WorkerTime)
  /// Caller cancelled a queued call before dispatch.
  CancelQueued(call_id~ : CallId)
  /// The newly spawned child completed its initialization.
  HandshakeOk(now~ : WorkerTime)
  /// Spawning the child or running initialization failed.
  SpawnOrHandshakeFailed(reason~ : String, now~ : WorkerTime)
  /// The active call returned a reply.
  CallFinished(call_id~ : CallId, now~ : WorkerTime)
  /// The final reply was buffered when the session exited.
  FinalReply(call_id~ : CallId, now~ : WorkerTime)
  /// An idle `Ready` worker exited unexpectedly before any call was sent.
  WorkerExitedUnexpectedly(reason~ : String, now~ : WorkerTime)
  /// A `Busy` worker crashed or exceeded its per-call timeout.
  WorkerCrashedOrTimedOut(
    reason~ : String,
    timed_out~ : Bool,
    now~ : WorkerTime,
  )
  /// The backoff timer elapsed and the slot may retry spawning.
  BackoffElapsed(now~ : WorkerTime)
  /// The idle timer fired while waiting for work.
  IdleExpired(now~ : WorkerTime)
  /// The pool requested graceful shutdown of this worker slot.
  StopRequested(now~ : WorkerTime)
  /// The child process exited or was killed during `Stopping`.
  ChildExitedOrKilled(now~ : WorkerTime)
  /// An opt-in heartbeat probe succeeded on a `Ready` session.
  HeartbeatOk
  /// An opt-in heartbeat probe failed or timed out on a `Ready` session.
  HeartbeatMissed(reason~ : String, now~ : WorkerTime)
}

///|
/// Effect returned by `WorkerSupervisor::step` for the async shell to execute.
#derive(Eq, Debug)
pub(all) enum SupervisorAction {
  /// Spawn a child worker process and perform initialization.
  SpawnWorker
  /// Dispatch the named call to the running worker.
  DispatchCall(call_id~ : CallId)
  /// Fail the named call with a human-readable reason.
  FailCall(call_id~ : CallId, reason~ : String)
  /// Fail the named call because the restart budget is exhausted.
  FailRestartBudgetExhausted(call_id~ : CallId)
  /// Fail the named call because the pool is stopping or stopped.
  FailStopping(call_id~ : CallId)
  /// Request a graceful end to this worker session.
  CloseWorkerInput
  /// Terminate the worker process immediately (after timeout or grace expiry).
  KillWorker
  /// Record an unexpected idle worker exit in the observer.
  RecordUnexpectedExit(reason~ : String)
  /// Schedule a wakeup at `until` to emit `BackoffElapsed`.
  ScheduleBackoffRetry(until~ : WorkerTime)
  /// Schedule a wakeup at `until` to emit `IdleExpired`.
  ScheduleIdleCheck(until~ : WorkerTime)
}

///|
/// Pure deterministic state machine for one supervised child worker slot.
#derive(Eq, Debug)
pub struct WorkerSupervisor {
  priv spec : WorkerSpec
  priv state : SupervisorState
  priv queue : PriorityCallQueue
  priv restart_timestamps : ReadOnlyArray[WorkerTime]
  priv missed_heartbeats : Int32
}

///|
/// Creates a new `WorkerSupervisor` in the `Idle` state with an empty queue.
pub fn WorkerSupervisor::WorkerSupervisor(
  spec~ : WorkerSpec = WorkerSpec::default(),
) -> WorkerSupervisor {
  {
    spec,
    state: Idle,
    queue: PriorityCallQueue::empty(),
    restart_timestamps: [],
    missed_heartbeats: 0,
  }
}

///|
/// Returns the immutable `WorkerSpec` governing this supervisor.
pub fn WorkerSupervisor::spec(self : WorkerSupervisor) -> WorkerSpec {
  self.spec
}

///|
/// Returns the current `SupervisorState`.
pub fn WorkerSupervisor::state(self : WorkerSupervisor) -> SupervisorState {
  self.state
}

///|
/// Returns the current two-tier `PriorityCallQueue`.
pub fn WorkerSupervisor::queue(self : WorkerSupervisor) -> PriorityCallQueue {
  self.queue
}

///|
/// Returns the recorded failure timestamps inside the sliding restart window.
pub fn WorkerSupervisor::restart_timestamps(
  self : WorkerSupervisor,
) -> ReadOnlyArray[WorkerTime] {
  self.restart_timestamps
}

///|
/// Returns the count of consecutive missed heartbeat probes on the current
/// `Ready` session.
pub fn WorkerSupervisor::missed_heartbeats(self : WorkerSupervisor) -> Int32 {
  self.missed_heartbeats
}

///|
/// Prunes restart timestamps strictly older than the sliding window ending at
/// `now`. Timestamps ahead of `now` (e.g. after a backward wall-clock step) are
/// retained so a clock adjustment cannot wipe an active crash loop.
fn prune_restarts(
  timestamps : ReadOnlyArray[WorkerTime],
  window : @lander_core.TimeLimit,
  now : WorkerTime,
) -> Array[WorkerTime] {
  let window_ms = window.to_millis().to_int64()
  let now_ms = now.to_int64()
  let kept : Array[WorkerTime] = []
  for ts in timestamps {
    let age = now_ms - ts.to_int64()
    if now_ms < ts.to_int64() || (age >= 0L && age < window_ms) {
      kept.push(ts)
    }
  }
  kept
}

///|
/// Add a positive duration without wrapping the clock at its upper bound.
fn add_millis(ts : WorkerTime, delta_ms : Int64) -> WorkerTime {
  let now = ts.to_int64()
  WorkerTime(
    if now > @int64.MAX_VALUE - delta_ms {
      @int64.MAX_VALUE
    } else {
      now + delta_ms
    },
  )
}

///|
/// Transitions after a worker failure (`SpawnOrHandshakeFailed`,
/// `WorkerCrashedOrTimedOut`, `WorkerExitedUnexpectedly`, or `FinalReply`)
/// according to `RestartPolicy` and `RestartBudget`.
fn WorkerSupervisor::record_failure(
  self : WorkerSupervisor,
  reason : String,
  now : WorkerTime,
  actions : Array[SupervisorAction],
  fail_queued_on_backoff~ : Bool,
) -> (WorkerSupervisor, ReadOnlyArray[SupervisorAction]) {
  let budget = self.spec.restart_budget
  let pruned = prune_restarts(self.restart_timestamps, budget.window, now)
  pruned.push(now)
  let next_restarts = ReadOnlyArray::from_array(pruned)
  match self.spec.restart_policy {
    Temporary => {
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailCall(call_id=item.call_id, reason~))
      }
      (
        {
          ..self,
          state: Idle,
          queue: empty_q,
          restart_timestamps: next_restarts,
          missed_heartbeats: 0,
        },
        ReadOnlyArray::from_array(actions),
      )
    }
    Permanent | Transient =>
      if next_restarts.length() >= budget.max_restarts.to_int() {
        let (drained, empty_q) = self.queue.drain_all()
        for item in drained {
          actions.push(FailRestartBudgetExhausted(call_id=item.call_id))
        }
        (
          {
            ..self,
            state: Escalated,
            queue: empty_q,
            restart_timestamps: next_restarts,
            missed_heartbeats: 0,
          },
          ReadOnlyArray::from_array(actions),
        )
      } else {
        let count : RestartCount = { value: next_restarts.length(), }
        let delay = budget.backoff_for(count)
        let until = add_millis(now, delay.to_millis().to_int64())
        let next_queue = if fail_queued_on_backoff {
          let (drained, empty_q) = self.queue.drain_all()
          for item in drained {
            actions.push(FailCall(call_id=item.call_id, reason~))
          }
          empty_q
        } else {
          if !self.queue.is_empty() {
            actions.push(ScheduleBackoffRetry(until~))
          }
          self.queue
        }
        (
          {
            ..self,
            state: Backoff(until~),
            queue: next_queue,
            restart_timestamps: next_restarts,
            missed_heartbeats: 0,
          },
          ReadOnlyArray::from_array(actions),
        )
      }
  }
}

///|
/// Total transition function over every `(SupervisorState, SupervisorEvent)`
/// pair. Never panics and always returns a valid next supervisor
/// plus the ordered list of actions for the async shell to execute.
pub fn WorkerSupervisor::step(
  self : WorkerSupervisor,
  event : SupervisorEvent,
) -> (WorkerSupervisor, ReadOnlyArray[SupervisorAction]) {
  // Queue-only cancellation applies uniformly across every state.
  if event is CancelQueued(call_id~) {
    let (_, next_queue) = self.queue.remove(call_id)
    return ({ ..self, queue: next_queue, }, [])
  }
  match (self.state, event) {
    // --- Idle ---
    (Idle, CallArrived(call_id~, priority~, ..)) => {
      let next_queue = self.queue.enqueue(call_id, priority)
      ({ ..self, state: Starting, queue: next_queue, }, [SpawnWorker])
    }
    (Idle, StopRequested(..)) => ({ ..self, state: Stopped, }, [])
    // --- Starting ---
    (Starting, CallArrived(call_id~, priority~, ..)) =>
      ({ ..self, queue: self.queue.enqueue(call_id, priority), }, [])
    (Starting, HandshakeOk(now~)) =>
      match self.queue.dequeue() {
        (Some(next), rest) =>
          (
            {
              ..self,
              state: Busy(active_call=next.call_id, started_at=now),
              queue: rest,
            },
            [DispatchCall(call_id=next.call_id)],
          )
        (None, rest) =>
          (
            {
              ..self,
              state: Ready(idle_since=now),
              queue: rest,
              missed_heartbeats: 0,
            },
            [],
          )
      }
    (Starting, SpawnOrHandshakeFailed(reason~, now~)) =>
      self.record_failure(reason, now, [], fail_queued_on_backoff=true)
    (Starting, StopRequested(..)) => {
      let actions : Array[SupervisorAction] = [CloseWorkerInput]
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      (
        { ..self, state: ShuttingDown(active_call=None), queue: empty_q, },
        ReadOnlyArray::from_array(actions),
      )
    }
    // --- Ready ---
    (Ready(..), CallArrived(call_id~, now~, ..)) =>
      (
        {
          ..self,
          state: Busy(active_call=call_id, started_at=now),
          missed_heartbeats: 0,
        },
        [DispatchCall(call_id~)],
      )
    (Ready(..), HeartbeatOk) => ({ ..self, missed_heartbeats: 0, }, [])
    (Ready(..), HeartbeatMissed(reason~, now~)) =>
      match self.spec.heartbeat {
        None => (self, [])
        Some(hb) => {
          let next_missed = self.missed_heartbeats + 1
          if next_missed >= hb.max_missed() {
            self.record_failure(
              reason,
              now,
              [KillWorker, RecordUnexpectedExit(reason~)],
              fail_queued_on_backoff=false,
            )
          } else {
            ({ ..self, missed_heartbeats: next_missed, }, [])
          }
        }
      }
    (Ready(..), WorkerExitedUnexpectedly(reason~, now~)) =>
      self.record_failure(
        reason,
        now,
        [RecordUnexpectedExit(reason~)],
        fail_queued_on_backoff=false,
      )
    (Ready(idle_since~), IdleExpired(now~)) => {
      let idle_timeout_ms = self.spec.idle_timeout.to_millis().to_int64()
      let idle_ms = now.to_int64() - idle_since.to_int64()
      if idle_ms >= idle_timeout_ms {
        ({ ..self, state: IdleRetiring, }, [CloseWorkerInput])
      } else {
        let until = add_millis(idle_since, idle_timeout_ms)
        (self, [ScheduleIdleCheck(until~)])
      }
    }
    (Ready(..), StopRequested(..)) =>
      ({ ..self, state: ShuttingDown(active_call=None), }, [CloseWorkerInput])
    // --- Busy ---
    (Busy(..), CallArrived(call_id~, priority~, ..)) =>
      ({ ..self, queue: self.queue.enqueue(call_id, priority), }, [])
    (Busy(active_call~, ..), FinalReply(call_id~, now~)) if call_id ==
      active_call =>
      self.record_failure(
        "worker exited after its final reply",
        now,
        [RecordUnexpectedExit(reason="worker exited after its final reply")],
        fail_queued_on_backoff=false,
      )
    (Busy(active_call~, ..), CallFinished(call_id~, now~)) =>
      if call_id != active_call {
        (self, [])
      } else {
        match self.queue.dequeue() {
          (Some(next), rest) =>
            (
              {
                ..self,
                state: Busy(active_call=next.call_id, started_at=now),
                queue: rest,
              },
              [DispatchCall(call_id=next.call_id)],
            )
          (None, rest) =>
            ({ ..self, state: Ready(idle_since=now), queue: rest, }, [])
        }
      }
    (Busy(active_call~, ..), WorkerCrashedOrTimedOut(reason~, timed_out~, now~)) => {
      let actions : Array[SupervisorAction] = []
      if timed_out {
        actions.push(KillWorker)
      }
      actions.push(FailCall(call_id=active_call, reason~))
      self.record_failure(reason, now, actions, fail_queued_on_backoff=false)
    }
    (Busy(active_call~, ..), StopRequested(..)) => {
      let actions : Array[SupervisorAction] = []
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      actions.push(CloseWorkerInput)
      (
        {
          ..self,
          state: ShuttingDown(active_call=Some(active_call)),
          queue: empty_q,
        },
        ReadOnlyArray::from_array(actions),
      )
    }
    // --- Backoff ---
    (Backoff(until~), CallArrived(call_id~, priority~, now~)) => {
      let next_queue = self.queue.enqueue(call_id, priority)
      if now.to_int64() >= until.to_int64() {
        ({ ..self, state: Starting, queue: next_queue, }, [SpawnWorker])
      } else {
        (
          { ..self, state: Backoff(until~), queue: next_queue, },
          [ScheduleBackoffRetry(until~)],
        )
      }
    }
    (Backoff(until~), BackoffElapsed(now~)) =>
      if now.to_int64() < until.to_int64() {
        if self.queue.is_empty() {
          (self, [])
        } else {
          (self, [ScheduleBackoffRetry(until~)])
        }
      } else if self.queue.is_empty() {
        ({ ..self, state: Idle, }, [])
      } else {
        ({ ..self, state: Starting, }, [SpawnWorker])
      }
    (Backoff(..), StopRequested(..)) => {
      let actions : Array[SupervisorAction] = []
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      (
        { ..self, state: Stopped, queue: empty_q, },
        ReadOnlyArray::from_array(actions),
      )
    }
    // --- Escalated ---
    (Escalated, CallArrived(call_id~, priority~, now~)) => {
      let budget = self.spec.restart_budget
      let pruned = prune_restarts(self.restart_timestamps, budget.window, now)
      let next_restarts = ReadOnlyArray::from_array(pruned)
      if next_restarts.length() < budget.max_restarts.to_int() {
        let next_queue = self.queue.enqueue(call_id, priority)
        (
          {
            ..self,
            state: Starting,
            queue: next_queue,
            restart_timestamps: next_restarts,
          },
          [SpawnWorker],
        )
      } else {
        (
          { ..self, restart_timestamps: next_restarts, },
          [FailRestartBudgetExhausted(call_id~)],
        )
      }
    }
    (Escalated, StopRequested(..)) => {
      let actions : Array[SupervisorAction] = []
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      (
        { ..self, state: Stopped, queue: empty_q, },
        ReadOnlyArray::from_array(actions),
      )
    }
    // --- IdleRetiring ---
    (IdleRetiring, CallArrived(call_id~, priority~, ..)) =>
      ({ ..self, queue: self.queue.enqueue(call_id, priority), }, [])
    (IdleRetiring, StopRequested(..)) => {
      let actions : Array[SupervisorAction] = []
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      (
        { ..self, state: ShuttingDown(active_call=None), queue: empty_q, },
        ReadOnlyArray::from_array(actions),
      )
    }
    (IdleRetiring, ChildExitedOrKilled(..)) =>
      if !self.queue.is_empty() {
        ({ ..self, state: Starting, }, [SpawnWorker])
      } else {
        ({ ..self, state: Idle, }, [])
      }
    // --- ShuttingDown ---
    (ShuttingDown(..), CallArrived(call_id~, ..)) =>
      (self, [FailStopping(call_id~)])
    (ShuttingDown(active_call~), ChildExitedOrKilled(..)) => {
      let actions : Array[SupervisorAction] = []
      if active_call is Some(id) {
        actions.push(
          FailCall(call_id=id, reason="Worker stopped before call completed"),
        )
      }
      let (drained, empty_q) = self.queue.drain_all()
      for item in drained {
        actions.push(FailStopping(call_id=item.call_id))
      }
      (
        { ..self, state: Stopped, queue: empty_q, },
        ReadOnlyArray::from_array(actions),
      )
    }
    // --- Stopped ---
    (Stopped, CallArrived(call_id~, ..)) => (self, [FailStopping(call_id~)])
    // All remaining (state, event) combinations are total no-ops.
    _ => (self, [])
  }
}

///|
pub extend SupervisorState with Eq::{not_equal, equal}

///|
pub extend SupervisorState with @debug.Debug::{to_repr}

///|
pub extend SupervisorEvent with Eq::{not_equal, equal}

///|
pub extend SupervisorEvent with @debug.Debug::{to_repr}

///|
pub extend SupervisorAction with Eq::{not_equal, equal}

///|
pub extend SupervisorAction with @debug.Debug::{to_repr}

///|
pub extend WorkerSupervisor with Eq::{not_equal, equal}

///|
pub extend WorkerSupervisor with @debug.Debug::{to_repr}

///|
/// A managed queue waits outside the slot until the slot offers capacity.
/// Use the same failure history as a direct call, including after retirement.
fn WorkerSupervisor::available_at(self : WorkerSupervisor) -> WorkerTime? {
  match self.state {
    Backoff(until~) => Some(until)
    Escalated => {
      let budget = self.spec.restart_budget
      let mut oldest = self.restart_timestamps[0]
      for stamp in self.restart_timestamps {
        if stamp.to_int64() < oldest.to_int64() {
          oldest = stamp
        }
      }
      Some(add_millis(oldest, budget.window.to_millis().to_int64()))
    }
    _ => None
  }
}

///|
fn WorkerSupervisor::prepare(
  self : WorkerSupervisor,
  now : WorkerTime,
) -> WorkerSupervisor? {
  if self.available_at() is Some(at) && now.to_int64() < at.to_int64() {
    return None
  }
  match self.state {
    Idle | Backoff(..) | Escalated => {
      let history = prune_restarts(
        self.restart_timestamps,
        self.spec.restart_budget.window,
        now,
      )
      Some({
        ..self,
        state: Starting,
        restart_timestamps: ReadOnlyArray::from_array(history),
      })
    }
    _ => None
  }
}
