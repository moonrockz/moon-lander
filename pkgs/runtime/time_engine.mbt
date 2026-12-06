// Time limits on the kernel engine. A limit follows the clock of the engine:
// the time that a driver supplies.

///|
/// The failure of a step that its time limit ended, when `with_timeout` got
/// no other error.
pub suberror TimeoutError

///|
/// Run `step` as a task with a timer of `millis` milliseconds that cancels
/// it, and wait for its end. A cancellation of the caller cancels the step,
/// waits for the step to end, and then continues in the caller, so the step
/// never outlives the call, as in core async.
async fn[X] run_with_limit(millis : Int32, step : async () -> X) -> Task[X] {
  let task = start_task(step, _ => ())
  let timer = scheduler.wake_after(millis.to_int64(), () => task.cancel())
  let caller_cancelled = @kernel.capture_cancel(
    () => {
      engine_wait(() => task.poll_end(), wake => task.waiters.add(wake))
      false
    },
    handler=() => {
      timer.cancel()
      task.cancel()
      protect_from_cancel(() => {
        engine_wait(() => task.poll_end(), wake => task.waiters.add(wake))
      })
      true
    },
  )
  timer.cancel()
  if caller_cancelled {
    @kernel.cancel_signal()
  }
  task
}

///|
/// Run `step` with a time limit of `millis` milliseconds on the clock of the
/// engine. When the limit ends the step, the call raises `error`.
pub async fn[X] with_timeout(
  millis : Int32,
  step : async () -> X,
  error~ : Error = TimeoutError,
) -> X {
  let task = run_with_limit(millis, step)
  match task.result {
    Done(value) => value
    Failed(failure) => raise failure
    Running | Ended => raise error
  }
}

///|
/// Run `step` with a time limit of `millis` milliseconds on the clock of the
/// engine. The result is `None` when the limit ends the step.
pub async fn[X] with_timeout_opt(millis : Int32, step : async () -> X) -> X? {
  let task = run_with_limit(millis, step)
  match task.result {
    Done(value) => Some(value)
    Failed(failure) => raise failure
    Running | Ended => None
  }
}
