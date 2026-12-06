///|
/// The failure of a run that cannot continue: the main task waits, no task is
/// ready and no timer exists (design add-runtime-scheduler, DRV-3).
pub suberror StallError {
  RunStalled(waiting~ : Int32)
}

///|
/// The end of a driver run.
priv enum Outcome[X] {
  Finished(X)
  Failed(Error)
}

///|
/// Run `main` to its end with a virtual clock, from sync code. When no task
/// is ready, the clock moves to the due time of the earliest timer, so the
/// run takes no real time. The run starts with an empty engine. It gives the
/// result or the failure of `main`, and raises `StallError` when the run
/// cannot continue.
pub fn[X] run_virtual(main : async () -> X) -> X raise {
  @runtime.engine_reset()
  let outcome : Ref[Outcome[X]?] = Ref(None)
  @runtime.engine_start(() => {
    let value = main() catch {
      error => {
        outcome.val = Some(Failed(error))
        return
      }
    }
    outcome.val = Some(Finished(value))
  })
  let mut time = @kernel.Instant::zero()
  let mut stalled : Int32 = 0
  for ;; {
    match @runtime.engine_step(time, @kernel.StepBudget::largest()) {
      Ready => ()
      WaitUntil(due) => time = due
      Idle(waiting~) => {
        stalled = waiting
        break
      }
    }
  }
  match outcome.val {
    Some(Finished(value)) => value
    Some(Failed(error)) => raise error
    None => raise RunStalled(waiting=stalled)
  }
}
