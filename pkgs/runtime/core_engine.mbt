// On native, js and wasm, the contract is `moonbitlang/core/async` itself.
// The package gives the core functions and types again, with no wrapper, so a
// contract value is a core value (design add-runtime-scheduler, API-1).

///|
pub using @aio {
  type TaskGroup,
  type Task,
  type Mutex,
  type Cond,
  type Semaphore,
  with_task_group,
  pause,
  sleep,
  now,
  with_timeout,
  with_timeout_opt,
  is_being_cancelled,
  handle_cancellation,
  protect_from_cancel,
  type WaitedTaskAlreadyCancelled,
  type TimeoutError,
}

///|
// The queue of the contract comes from the aqueue package of core async,
// with its kind and its close failure.
pub using @aqueue {type Queue, type Kind, type QueueAlreadyClosed}
