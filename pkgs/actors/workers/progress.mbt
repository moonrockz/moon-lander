///|
/// A worker session that can emit zero or more typed partial updates `P`
/// during an active call before returning the final reply `R`.
pub struct ProgressiveSession[Q, P, R] {
  priv initialize : async () -> Result[Unit, String] noraise
  priv invoke : async (CallId, Q, (P) -> Unit) -> Result[R, String] noraise
  priv close : () -> Unit
  priv kill : () -> Unit
  priv wait_exit : async () -> Int32 noraise
}

///|
/// Bind lifecycle and progressive invocation operations to one worker session.
pub fn[Q, P, R] ProgressiveSession::ProgressiveSession(
  initialize~ : async () -> Result[Unit, String] noraise,
  invoke~ : async (CallId, Q, (P) -> Unit) -> Result[R, String] noraise,
  close~ : () -> Unit,
  kill~ : () -> Unit,
  wait_exit~ : async () -> Int32 noraise,
) -> ProgressiveSession[Q, P, R] {
  { initialize, invoke, close, kill, wait_exit, }
}

///|
priv struct ProgressiveEnvelope[Q, P] {
  request : Q
  on_partial : (P) -> Unit
  active : Ref[Bool]
}

///|
/// A managed pool whose sessions emit ordered typed partial updates before the
/// final reply while keeping all `ManagedPool` sizing, admission, and deadline
/// guarantees intact.
pub struct ProgressivePool[Q, P, R] {
  priv inner : ManagedPool[ProgressiveEnvelope[Q, P], R]
}

///|
/// Start a `ProgressivePool` in the caller's scope. Late partial updates
/// emitted after the final reply, timeout, cancellation, or session teardown
/// are dropped automatically.
pub fn[Q, P, R] ProgressivePool::start(
  launch~ : (async () -> Unit) -> Unit,
  driver~ : async (Slot) -> Result[ProgressiveSession[Q, P, R], String] noraise,
  sizing~ : PoolSizing,
  dispatch~ : DispatchPolicy[Q],
  limits~ : QueueLimits,
  spec~ : WorkerSpec = WorkerSpec::default(),
  now~ : () -> WorkerTime = () => WorkerTime(@runtime.now()),
  observe? : async (WorkerEvent) -> Unit noraise,
  measure? : (PoolMetrics) -> Unit,
) -> ProgressivePool[Q, P, R] {
  let inner_dispatch : DispatchPolicy[ProgressiveEnvelope[Q, P]] = match
    dispatch {
    FirstAvailable => FirstAvailable
    Keyed(hash, same) =>
      Keyed(env => hash(env.request), (a, b) => same(a.request, b.request))
  }
  let inner = ManagedPool::start(
    launch~,
    driver=slot => {
      match driver(slot) {
        Err(reason) => Err(reason)
        Ok(session) => {
          let alive = Ref(true)
          let active_gate : Ref[Ref[Bool]?] = Ref(None)
          let invalidate = () => {
            alive.val = false
            if active_gate.val is Some(gate) {
              gate.val = false
              active_gate.val = None
            }
          }
          Ok(
            Session(
              initialize=session.initialize,
              invoke=(call_id, envelope : ProgressiveEnvelope[Q, P]) => {
                if !alive.val || !envelope.active.val {
                  return Err("progressive call already closed")
                }
                let call_active = Ref(true)
                active_gate.val = Some(call_active)
                defer {
                  call_active.val = false
                  active_gate.val = None
                }
                let emit = (partial : P) => {
                  if alive.val && envelope.active.val && call_active.val {
                    (envelope.on_partial)(partial)
                  }
                }
                (session.invoke)(call_id, envelope.request, emit)
              },
              close=() => {
                invalidate()
                (session.close)()
              },
              kill=() => {
                invalidate()
                (session.kill)()
              },
              wait_exit=session.wait_exit,
            ),
          )
        }
      }
    },
    sizing~,
    dispatch=inner_dispatch,
    limits~,
    spec~,
    now~,
    observe?,
    measure?,
  )
  { inner, }
}

///|
/// Submit one call with a typed partial-progress callback. Partial updates are
/// delivered in emission order while the call is active and dropped once the
/// call settles, times out, or cancels.
pub async fn[Q, P, R] ProgressivePool::call(
  self : ProgressivePool[Q, P, R],
  priority : CallPriority,
  request : Q,
  on_partial~ : (P) -> Unit,
  admission~ : AdmissionPolicy = Reject,
  deadline? : Deadline,
  retry~ : RetryPolicy = NoRetry,
) -> R raise WorkerPoolError {
  let active = Ref(true)
  defer {
    active.val = false
  }
  self.inner.call(
    priority,
    { request, on_partial, active, },
    admission~,
    deadline?,
    retry~,
  )
}

///|
/// Current metrics snapshot of the underlying pool.
pub fn[Q, P, R] ProgressivePool::metrics(
  self : ProgressivePool[Q, P, R],
) -> PoolMetrics {
  self.inner.metrics()
}

///|
/// Close admission and join every worker slot.
pub async fn[Q, P, R] ProgressivePool::shutdown(
  self : ProgressivePool[Q, P, R],
) -> Unit noraise {
  self.inner.shutdown()
}
