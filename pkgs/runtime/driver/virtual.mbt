///|
/// Run `main` to its end with a virtual clock, from sync code. When no task
/// is ready, the clock moves to the due time of the earliest timer, so the
/// run takes no real time. The run starts with an empty engine. It gives the
/// result or the failure of `main`, and raises `StallError` when the run
/// cannot continue.
pub fn[X] run_virtual(main : async () -> X) -> X raise {
  let outcome = start_run(main)
  let mut time = @kernel.Instant::zero()
  let mut waiting : Int32 = 0
  for ;; {
    match @runtime.engine_step(time, @kernel.StepBudget::largest()) {
      Ready => ()
      WaitUntil(due) => time = due
      Idle(waiting=count) => {
        waiting = count
        break
      }
    }
  }
  settle(outcome, waiting)
}
