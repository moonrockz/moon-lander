///|
/// A run for a host that owns the loop, such as a page: start the main task,
/// call `step` with the time of the host, and read the result (design
/// add-runtime-scheduler, DRV-1). The host brings events through sync
/// operations of contract values, such as `Queue::try_put`, and then calls
/// `step`.
struct Pump[X] {
  outcome : Ref[Outcome[X]?]
}

///|
/// Reset the engine and start `main` as the task of a new run.
pub fn[X] Pump::start(main : async () -> X) -> Pump[X] {
  { outcome: start_run(main), }
}

///|
/// Run one step at `millis` on the clock of the host and report the next
/// action: run again, wait until a time, or idle. The step does bounded work
/// and never blocks. `budget` limits the task continuations of the step;
/// without it the step runs until no task is ready.
pub fn[X] Pump::step(
  self : Pump[X],
  millis : Int64,
  budget? : @kernel.StepBudget,
) -> @kernel.Next {
  ignore(self.outcome)
  let budget = match budget {
    Some(given) => given
    None => @kernel.StepBudget::largest()
  }
  @runtime.engine_step(@kernel.Instant::from_millis(millis), budget)
}

///|
/// The result of the main task: `None` while it runs, its value after it
/// ends. A failure of the main task raises here. The pump never raises the
/// stall failure: the host can still bring an event (design DRV-3).
pub fn[X] Pump::result(self : Pump[X]) -> X? raise {
  match self.outcome.val {
    None => None
    Some(Finished(value)) => Some(value)
    Some(Failed(error)) => raise error
  }
}
