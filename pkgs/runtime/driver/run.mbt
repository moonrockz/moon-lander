// The common run plumbing of the drivers: each run starts with an empty
// engine and stores the end of its main task.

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
/// Reset the engine and start `main` as its task. The result holds the end
/// of the task after it ends.
fn[X] start_run(main : async () -> X) -> Ref[Outcome[X]?] {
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
  outcome
}

///|
/// The value of the run, the failure of the main task, or the typed stall
/// failure when the main task did not end.
fn[X] settle(outcome : Ref[Outcome[X]?], waiting : Int32) -> X raise {
  match outcome.val {
    Some(Finished(value)) => value
    Some(Failed(error)) => raise error
    None => raise RunStalled(waiting~)
  }
}
