///|
/// A moment on the clock of a scheduler, in milliseconds. A driver supplies
/// each run step with one; the kernel reads no clock. The value is valid by
/// construction.
#derive(Eq, Compare, Debug)
struct Instant {
  millis : Int64
}

///|
/// The instant `millis` milliseconds after the start of the clock.
pub fn Instant::from_millis(millis : Int64) -> Instant {
  { millis, }
}

///|
/// The start of the clock.
pub fn Instant::zero() -> Instant {
  { millis: 0L, }
}

///|
/// The milliseconds of the instant.
pub fn Instant::to_millis(self : Instant) -> Int64 {
  self.millis
}

///|
/// The rule that a step budget input breaks.
#derive(Eq, Debug)
pub(all) enum StepBudgetRule {
  /// The count of task continuations must be above zero.
  Positive
}

///|
/// The failure of a step budget input: the input and the rule it breaks.
#derive(Debug)
pub suberror StepBudgetError {
  InvalidStepBudget(input~ : Int32, rule~ : StepBudgetRule)
}

///|
/// How many task continuations one run step may make. The budget keeps a host
/// responsive: tasks that yield in a loop cannot keep one step busy without
/// end.
struct StepBudget {
  count : Int32
}

///|
/// A budget of `count` task continuations. It rejects a count at or below
/// zero.
pub fn StepBudget::from_int(count : Int32) -> StepBudget raise StepBudgetError {
  guard count > 0 else { raise InvalidStepBudget(input=count, rule=Positive) }
  { count, }
}

///|
/// The largest budget. It cannot fail: a run with a virtual clock and a
/// blocking run use it, because no host waits on their steps.
pub fn StepBudget::largest() -> StepBudget {
  { count: 2147483647, }
}

///|
/// The count of task continuations of the budget.
pub fn StepBudget::to_int(self : StepBudget) -> Int32 {
  self.count
}
