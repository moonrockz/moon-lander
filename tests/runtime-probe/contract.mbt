// Each function below uses a part of the contract of
// `moonrockz/moon-lander-runtime`, with no target condition. The probe only
// compiles; no test runs it.

///|
/// The private failure of the probe calls.
priv suberror ProbeError

///|
/// Use each task-group name: `with_task_group`, `spawn` with its options,
/// `spawn_bg`, `add_defer`, `Task` with `wait`, `try_wait` and `cancel`, and
/// `WaitedTaskAlreadyCancelled`.
pub async fn tasks_probe() -> Array[String] {
  let log : Array[String] = []
  @runtime.with_task_group(group => {
    group.add_defer(() => log.push("cleanup"))
    let task = group.spawn(() => 1, no_wait=false, allow_failure=false)
    group.spawn_bg(no_wait=true, allow_failure=true, () => @runtime.pause())
    log.push("value \{task.wait()}")
    let again = task.try_wait() catch {
      @runtime.WaitedTaskAlreadyCancelled => None
      _ => None
    }
    if again is Some(value) {
      log.push("again \{value}")
    }
    task.cancel()
  })
  log
}

///|
/// Use `return_immediately`.
pub async fn end_probe() -> Unit {
  @runtime.with_task_group(group => {
    group.spawn_bg(() => @runtime.sleep(1))
    group.return_immediately()
  })
}

///|
/// Use each cancellation name: `handle_cancellation`, `protect_from_cancel`
/// and `is_being_cancelled`.
pub async fn cancellation_probe() -> Array[String] {
  let log : Array[String] = []
  let outcome = @runtime.handle_cancellation(() => {
    @runtime.protect_from_cancel(() => {
      @runtime.sleep(1)
      @runtime.is_being_cancelled()
    })
  })
  match outcome {
    Some(check) => log.push("check \{check}")
    None => log.push("cancelled")
  }
  log
}

///|
/// Use each time name: `now`, `sleep`, `pause`, `with_timeout` with and
/// without an error, `with_timeout_opt` and `TimeoutError`.
pub async fn time_probe() -> Array[String] {
  let log : Array[String] = []
  let start = @runtime.now()
  @runtime.sleep(1)
  @runtime.pause()
  log.push("elapsed \{@runtime.now() - start}")
  let limited = @runtime.with_timeout(5, error=ProbeError, () => 1) catch {
    ProbeError => 0
    @runtime.TimeoutError => 0
    _ => 0
  }
  log.push("limited \{limited}")
  let plain = @runtime.with_timeout(5, () => 2) catch { _ => 0 }
  log.push("plain \{plain}")
  let optional : Int32? = @runtime.with_timeout_opt(5, () => 3)
  log.push(if optional is Some(_) { "some" } else { "none" })
  log
}

///|
/// Use each coordination name: `Mutex`, `Cond`, `Semaphore`, and `Queue`
/// with each `Kind` and `QueueAlreadyClosed`.
pub async fn coordination_probe() -> Array[String] {
  let log : Array[String] = []
  let mutex = @runtime.Mutex()
  mutex.acquire()
  if !mutex.try_acquire() {
    log.push("held")
  }
  mutex.release()
  let cond = @runtime.Cond()
  @runtime.with_task_group(group => {
    group.spawn_bg(() => cond.wait())
    group.spawn_bg(() => cond.wait())
    @runtime.pause()
    cond.signal()
    cond.broadcast()
  })
  let semaphore = @runtime.Semaphore(2, initial_value=1)
  semaphore.acquire()
  if !semaphore.try_acquire() {
    log.push("empty")
  }
  semaphore.release()
  let unbounded : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)
  let blocking : @runtime.Queue[Int32] = @runtime.Queue(kind=Blocking(2))
  let oldest : @runtime.Queue[Int32] = @runtime.Queue(kind=DiscardOldest(2))
  let latest : @runtime.Queue[Int32] = @runtime.Queue(kind=DiscardLatest(2))
  unbounded.put(1)
  log.push("got \{unbounded.get()}")
  if blocking.try_put(2) {
    log.push("stored")
  }
  if oldest.try_get() is Some(_) {
    log.push("old")
  }
  latest.close(error=ProbeError, clear=true)
  let closed = latest.try_put(3) catch {
    @runtime.QueueAlreadyClosed => false
    ProbeError => false
    _ => false
  }
  log.push(if closed { "open" } else { "closed" })
  log
}
