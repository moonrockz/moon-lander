///|
/// The elapsed host time since `origin`, in milliseconds.
fn host_millis(origin : @bench.Timestamp) -> Int64 {
  (@bench.monotonic_clock_end(origin) / 1000.0).to_int64()
}

///|
/// Run `main` to its end with the real clock of the host, from sync code.
/// The run returns only after each task that `main` started ended. It gives
/// the result or the failure of `main`, and raises `StallError` when the run
/// cannot continue.
///
/// The host gives a wasm-gc program no timer, so when no task is ready the
/// driver reads the clock in a loop until the earliest timer is due. It uses
/// a processor core during that wait (design add-runtime-scheduler, DRV-2).
/// A host with its own timer, such as a page, uses `Pump`.
pub fn[X] run_blocking(main : async () -> X) -> X raise {
  let outcome = start_run(main)
  let origin = @bench.monotonic_clock_start()
  let mut waiting : Int32 = 0
  for ;; {
    let now = @kernel.Instant::from_millis(host_millis(origin))
    match @runtime.engine_step(now, @kernel.StepBudget::largest()) {
      Ready => ()
      WaitUntil(due) =>
        while host_millis(origin) < due.to_millis() {
          // DRV-2: read the clock until the timer is due.
        }
      Idle(waiting=count) => {
        waiting = count
        break
      }
    }
  }
  settle(outcome, waiting)
}
