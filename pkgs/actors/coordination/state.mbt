///|
/// Events driven into the pure scatter-gather state machine.
#derive(Eq, Debug)
pub(all) enum GatherEvent[R, E] {
  /// Begin launching up to `FanOutLimit` branches.
  Start
  /// An active branch succeeded with a result.
  BranchSucceeded(BranchId, R)
  /// An active branch failed with a typed error.
  BranchFailed(BranchId, E)
  /// An active branch expired before completing.
  BranchExpired(BranchId)
  /// An active branch settled as cancelled.
  BranchCancelled(BranchId)
  /// The coordination deadline elapsed.
  DeadlineReached
  /// External cancellation was requested.
  CancelRequested
}

///|
/// Effect commands emitted by `GatherState::step` for the runtime driver.
#derive(Eq, Debug)
pub(all) enum GatherAction {
  /// Start executing this branch.
  Launch(BranchId)
  /// Request cancellation of these currently active branches.
  CancelActive(ReadOnlyArray[BranchId])
  /// The coordination run has settled with this status.
  Complete(GatherStatus)
}

///|
priv enum SlotStatus[R, E] {
  Pending
  Active
  Done(BranchOutcome[R, E])
}

///|
/// Pure, immutable state machine for scatter-gather completion policies,
/// bounded concurrency, deadline expiry, and early cancellation.
pub struct GatherState[R, E] {
  priv order : ReadOnlyArray[BranchId]
  priv slots : ReadOnlyArray[SlotStatus[R, E]]
  priv policy : CompletionPolicy
  priv limit : FanOutLimit
  priv settled : GatherStatus?
}

///|
/// Construct an initial `GatherState` after checking non-empty unique branch
/// identifiers and quorum bounds.
pub fn[R, E] GatherState::new(
  branch_ids : ReadOnlyArray[BranchId],
  policy~ : CompletionPolicy,
  limit~ : FanOutLimit,
) -> GatherState[R, E] raise CoordinationError {
  guard !branch_ids.is_empty() else { raise EmptyBranches }
  let seen : @hashset.HashSet[BranchId] = @hashset.HashSet([])
  for id in branch_ids {
    guard !seen.contains(id) else { raise DuplicateBranch(id) }
    seen.insert(id)
  }
  if policy is Quorum(quorum) && quorum.to_int() > branch_ids.length() {
    raise QuorumExceedsBranches(quorum~, branches=branch_ids.length())
  }
  let slots = ReadOnlyArray::from_array(
    Array::make(branch_ids.length(), SlotStatus::Pending),
  )
  { order: branch_ids, slots, policy, limit, settled: None, }
}

///|
/// True once the coordination run has settled.
pub fn[R, E] GatherState::is_settled(self : GatherState[R, E]) -> Bool {
  self.settled is Some(_)
}

///|
/// Build an immutable `GatherReport` in original branch submission order.
pub fn[R, E] GatherState::report(
  self : GatherState[R, E],
) -> GatherReport[R, E] {
  let status = self.settled.unwrap_or(Cancelled)
  let entries : Array[BranchEntry[R, E]] = []
  for i in 0..<self.order.length() {
    let outcome : BranchOutcome[R, E] = match self.slots[i] {
      Done(done) => done
      Pending | Active => if status is Expired { Expired } else { Cancelled }
    }
    entries.push({ id: self.order[i], outcome, })
  }
  { status, entries: ReadOnlyArray::from_array(entries), }
}

///|
fn[R, E] GatherState::index_of(
  self : GatherState[R, E],
  id : BranchId,
) -> Int32? {
  for i in 0..<self.order.length() {
    if self.order[i] == id {
      return Some(i)
    }
  }
  None
}

///|
fn[R, E] settle_state(
  order : ReadOnlyArray[BranchId],
  slots : Array[SlotStatus[R, E]],
  policy : CompletionPolicy,
  limit : FanOutLimit,
  status : GatherStatus,
  unfinished_outcome : BranchOutcome[R, E],
) -> (GatherState[R, E], ReadOnlyArray[GatherAction]) {
  let to_cancel : Array[BranchId] = []
  for i in 0..<slots.length() {
    match slots[i] {
      Active => {
        to_cancel.push(order[i])
        slots[i] = Done(unfinished_outcome)
      }
      Pending => slots[i] = Done(unfinished_outcome)
      Done(_) => ()
    }
  }
  let actions : Array[GatherAction] = []
  if !to_cancel.is_empty() {
    actions.push(CancelActive(ReadOnlyArray::from_array(to_cancel)))
  }
  actions.push(Complete(status))
  (
    {
      order,
      slots: ReadOnlyArray::from_array(slots),
      policy,
      limit,
      settled: Some(status),
    },
    ReadOnlyArray::from_array(actions),
  )
}

///|
fn[R, E] launch_available(
  order : ReadOnlyArray[BranchId],
  slots : Array[SlotStatus[R, E]],
  policy : CompletionPolicy,
  limit : FanOutLimit,
) -> (GatherState[R, E], ReadOnlyArray[GatherAction]) {
  let mut active = 0
  for slot in slots {
    if slot is Active {
      active += 1
    }
  }
  let actions : Array[GatherAction] = []
  let max_active = limit.to_int()
  for i in 0..<slots.length() {
    if active >= max_active {
      break
    }
    if slots[i] is Pending {
      slots[i] = Active
      active += 1
      actions.push(Launch(order[i]))
    }
  }
  (
    {
      order,
      slots: ReadOnlyArray::from_array(slots),
      policy,
      limit,
      settled: None,
    },
    ReadOnlyArray::from_array(actions),
  )
}

///|
/// Advance the state machine by one event and return the updated immutable
/// state plus any actions for the driver.
pub fn[R, E] GatherState::step(
  self : GatherState[R, E],
  event : GatherEvent[R, E],
) -> (GatherState[R, E], ReadOnlyArray[GatherAction]) {
  if self.settled is Some(_) {
    return (self, ReadOnlyArray::from_array([]))
  }
  let slots : Array[SlotStatus[R, E]] = Array::makei(self.slots.length(), i => {
    self.slots[i]
  })
  match event {
    Start => launch_available(self.order, slots, self.policy, self.limit)
    CancelRequested =>
      settle_state(
        self.order,
        slots,
        self.policy,
        self.limit,
        Cancelled,
        Cancelled,
      )
    DeadlineReached => {
      let mut succeeded = 0
      for slot in slots {
        if slot is Done(Succeeded(_)) {
          succeeded += 1
        }
      }
      let status : GatherStatus = match self.policy {
        BestEffort => Satisfied
        All => if succeeded == slots.length() { Satisfied } else { Expired }
        FirstSuccessful => if succeeded >= 1 { Satisfied } else { Expired }
        Quorum(k) => if succeeded >= k.to_int() { Satisfied } else { Expired }
      }
      settle_state(self.order, slots, self.policy, self.limit, status, Expired)
    }
    BranchSucceeded(id, value) =>
      apply_branch_outcome(
        self,
        slots,
        id,
        Succeeded(value),
        caused_by_expiry=false,
      )
    BranchFailed(id, err) =>
      apply_branch_outcome(self, slots, id, Failed(err), caused_by_expiry=false)
    BranchExpired(id) =>
      apply_branch_outcome(self, slots, id, Expired, caused_by_expiry=true)
    BranchCancelled(id) =>
      apply_branch_outcome(self, slots, id, Cancelled, caused_by_expiry=false)
  }
}

///|
fn[R, E] apply_branch_outcome(
  state : GatherState[R, E],
  slots : Array[SlotStatus[R, E]],
  id : BranchId,
  outcome : BranchOutcome[R, E],
  caused_by_expiry~ : Bool,
) -> (GatherState[R, E], ReadOnlyArray[GatherAction]) {
  guard state.index_of(id) is Some(index) else {
    return (state, ReadOnlyArray::from_array([]))
  }
  guard slots[index] is Active else {
    return (state, ReadOnlyArray::from_array([]))
  }
  slots[index] = Done(outcome)
  let mut succeeded = 0
  let mut failed = 0
  let mut expired = 0
  let mut remaining = 0
  for slot in slots {
    match slot {
      Done(Succeeded(_)) => succeeded += 1
      Done(Failed(_)) => failed += 1
      Done(Expired) => expired += 1
      Done(Cancelled) => ()
      Pending | Active => remaining += 1
    }
  }
  let failure_status : GatherStatus = if failed == 0 &&
    (caused_by_expiry || expired > 0) {
    Expired
  } else {
    Failed
  }
  match state.policy {
    All =>
      if succeeded == slots.length() {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          Satisfied,
          Cancelled,
        )
      } else if !(outcome is Succeeded(_)) {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          failure_status,
          Cancelled,
        )
      } else {
        launch_available(state.order, slots, state.policy, state.limit)
      }
    FirstSuccessful =>
      if succeeded >= 1 {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          Satisfied,
          Cancelled,
        )
      } else if remaining == 0 {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          failure_status,
          Cancelled,
        )
      } else {
        launch_available(state.order, slots, state.policy, state.limit)
      }
    Quorum(k) => {
      let needed = k.to_int()
      if succeeded >= needed {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          Satisfied,
          Cancelled,
        )
      } else if succeeded + remaining < needed {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          failure_status,
          Cancelled,
        )
      } else {
        launch_available(state.order, slots, state.policy, state.limit)
      }
    }
    BestEffort =>
      if remaining == 0 {
        settle_state(
          state.order,
          slots,
          state.policy,
          state.limit,
          Satisfied,
          Cancelled,
        )
      } else {
        launch_available(state.order, slots, state.policy, state.limit)
      }
  }
}
