///|
/// The rule of a branch identifier that an input breaks.
#derive(Eq, Debug)
pub enum BranchIdRule {
  /// The text is empty.
  Empty
  /// The text has more than 128 characters.
  TooLong
  /// The text contains an ASCII control character.
  ControlCharacter(Char)
}

///|
/// Errors raised when parsing coordination inputs or validating a scatter-gather
/// configuration before any branch starts.
#derive(Eq, Debug)
pub(all) suberror CoordinationError {
  /// No branches were provided.
  EmptyBranches
  /// Two branches shared the same identifier.
  DuplicateBranch(BranchId)
  /// A branch identifier broke a naming rule.
  InvalidBranchId(input~ : String, rule~ : BranchIdRule)
  /// The concurrency limit was zero or negative.
  NonPositiveFanOutLimit(Int32)
  /// The quorum count was zero or negative.
  NonPositiveQuorum(Int32)
  /// The quorum count exceeded the number of branches.
  QuorumExceedsBranches(quorum~ : QuorumCount, branches~ : Int32)
}

///|
/// A non-empty, printable identifier for one branch in a coordination run
/// (1 to 128 characters, no ASCII control characters).
#derive(Eq, Compare, Hash, Debug)
pub struct BranchId {
  priv text : String
}

///|
const MAX_BRANCH_ID_LENGTH : Int32 = 128

///|
/// Parse `text` as a `BranchId`.
pub fn BranchId::parse(text : String) -> BranchId raise CoordinationError {
  let chars = text.to_array()
  guard chars.length() > 0 else {
    raise InvalidBranchId(input=text, rule=Empty)
  }
  guard chars.length() <= MAX_BRANCH_ID_LENGTH else {
    raise InvalidBranchId(input=text, rule=TooLong)
  }
  for c in chars {
    guard c >= ' ' && c != '\u{7f}' else {
      raise InvalidBranchId(input=text, rule=ControlCharacter(c))
    }
  }
  { text, }
}

///|
/// The branch identifier text as parsed.
pub fn BranchId::to_string(self : BranchId) -> String {
  self.text
}

///|
/// A checked positive limit on branches running at the same time.
#derive(Eq, Compare, Debug)
pub struct FanOutLimit {
  priv value : Int32
}

///|
/// Parse a positive concurrency limit.
pub fn FanOutLimit::from_int(
  value : Int32,
) -> FanOutLimit raise CoordinationError {
  guard value > 0 else { raise NonPositiveFanOutLimit(value) }
  { value, }
}

///|
/// The positive concurrency limit as an integer.
pub fn FanOutLimit::to_int(self : FanOutLimit) -> Int32 {
  self.value
}

///|
/// A checked positive minimum number of successful branches required to satisfy
/// a `Quorum` completion policy.
#derive(Eq, Compare, Debug)
pub struct QuorumCount {
  priv value : Int32
}

///|
/// Parse a positive quorum count.
pub fn QuorumCount::from_int(
  value : Int32,
) -> QuorumCount raise CoordinationError {
  guard value > 0 else { raise NonPositiveQuorum(value) }
  { value, }
}

///|
/// The positive quorum count as an integer.
pub fn QuorumCount::to_int(self : QuorumCount) -> Int32 {
  self.value
}

///|
/// Rule that decides when a scatter-gather run settles and cancels remaining
/// work.
#derive(Eq, Debug)
pub(all) enum CompletionPolicy {
  /// Require every branch to succeed; fail fast on the first failure or expiry.
  All
  /// Settle on the first branch that succeeds; fail only if all branches fail.
  FirstSuccessful
  /// Settle when at least `QuorumCount` branches succeed, or fail early when
  /// reaching the quorum becomes impossible.
  Quorum(QuorumCount)
  /// Collect all branch outcomes that settle before the deadline without
  /// failing early on individual branch failures.
  BestEffort
}

///|
/// One branch input with a unique identifier and typed request payload.
#derive(Eq, Debug)
pub(all) struct Branch[Q] {
  id : BranchId
  payload : Q
}

///|
/// Final outcome recorded for one branch.
#derive(Eq, Debug)
pub(all) enum BranchOutcome[R, E] {
  /// The branch returned a result.
  Succeeded(R)
  /// The branch returned a typed failure.
  Failed(E)
  /// The branch did not finish before the coordination deadline.
  Expired
  /// The branch was cancelled after the completion policy settled or the caller
  /// cancelled the run.
  Cancelled
}

///|
/// One branch identifier paired with its settled outcome.
#derive(Eq, Debug)
pub(all) struct BranchEntry[R, E] {
  id : BranchId
  outcome : BranchOutcome[R, E]
}

///|
/// Overall settlement status of a scatter-gather run.
#derive(Eq, Debug)
pub(all) enum GatherStatus {
  /// The completion policy was satisfied.
  Satisfied
  /// The completion policy could not be satisfied due to branch failures.
  Failed
  /// The deadline expired before the completion policy could be satisfied.
  Expired
  /// The coordination run was cancelled externally.
  Cancelled
}

///|
/// Immutable summary of a completed scatter-gather run. Entries always appear
/// in original branch submission order.
#derive(Eq, Debug)
pub struct GatherReport[R, E] {
  priv status : GatherStatus
  priv entries : ReadOnlyArray[BranchEntry[R, E]]
}

///|
/// Overall settlement status.
pub fn[R, E] GatherReport::status(self : GatherReport[R, E]) -> GatherStatus {
  self.status
}

///|
/// True when the completion policy settled as `Satisfied`.
pub fn[R, E] GatherReport::is_satisfied(self : GatherReport[R, E]) -> Bool {
  self.status is Satisfied
}

///|
/// Every branch outcome in original branch order.
pub fn[R, E] GatherReport::entries(
  self : GatherReport[R, E],
) -> ReadOnlyArray[BranchEntry[R, E]] {
  self.entries
}

///|
/// All successful `(BranchId, R)` pairs in original branch order.
pub fn[R, E] GatherReport::succeeded(
  self : GatherReport[R, E],
) -> ReadOnlyArray[(BranchId, R)] {
  let results : Array[(BranchId, R)] = []
  for entry in self.entries {
    if entry.outcome is Succeeded(value) {
      results.push((entry.id, value))
    }
  }
  ReadOnlyArray::from_array(results)
}

///|
/// The first successful `(BranchId, R)` pair in original branch order, if any.
pub fn[R, E] GatherReport::first_success(
  self : GatherReport[R, E],
) -> (BranchId, R)? {
  for entry in self.entries {
    if entry.outcome is Succeeded(value) {
      return Some((entry.id, value))
    }
  }
  None
}

///|
/// Result of a partitioned `map_reduce` run: the reduced value over succeeded
/// partitions in original partition order alongside the full scatter-gather
/// report.
#derive(Eq, Debug)
pub struct MapReduceReport[R, M, E] {
  priv reduced : R
  priv report : GatherReport[M, E]
}

///|
/// The reduced value produced by folding succeeded partitions in order.
pub fn[R, M, E] MapReduceReport::reduced(self : MapReduceReport[R, M, E]) -> R {
  self.reduced
}

///|
/// The underlying scatter-gather report for all partitions.
pub fn[R, M, E] MapReduceReport::report(
  self : MapReduceReport[R, M, E],
) -> GatherReport[M, E] {
  self.report
}

///|
/// True when the completion policy settled as `Satisfied`.
pub fn[R, M, E] MapReduceReport::is_satisfied(
  self : MapReduceReport[R, M, E],
) -> Bool {
  self.report.is_satisfied()
}
