///|
/// Run independent typed branches concurrently up to `limit`, settling and
/// cooperatively cancelling remaining branches according to `policy` and
/// `deadline`.
///
/// Works with any async call target (for example `ManagedPool::call`,
/// `WorkerPool::call`, `Router::ask`, or a direct actor request) across all
/// four supported targets (`wasm`, `wasm-gc`, `js`, `native`).
pub async fn[Q, R, E] scatter_gather(
  branches : ReadOnlyArray[Branch[Q]],
  invoke~ : async (BranchId, Q, @workers.Deadline?) -> Result[R, E] noraise,
  policy~ : CompletionPolicy = All,
  limit? : FanOutLimit,
  deadline? : @workers.Deadline,
) -> GatherReport[R, E] raise CoordinationError {
  guard !branches.is_empty() else { raise EmptyBranches }
  let effective_limit = match limit {
    Some(value) => value
    None => FanOutLimit::from_int(branches.length())
  }
  let ids : Array[BranchId] = []
  let payloads : Map[BranchId, Q] = Map([])
  for branch in branches {
    ids.push(branch.id)
    payloads[branch.id] = branch.payload
  }
  let mut state : GatherState[R, E] = GatherState::new(
    ReadOnlyArray::from_array(ids),
    policy~,
    limit=effective_limit,
  )
  if deadline is Some(limit_at) && limit_at.expired() {
    let (done, _) = state.step(DeadlineReached)
    return done.report()
  }
  let events : @runtime.Queue[GatherEvent[R, E]] = @runtime.Queue(
    kind=Unbounded,
  )
  fn emit(ev : GatherEvent[R, E]) -> Unit {
    ignore(events.try_put(ev)) catch {
      _ => ()
    }
  }
  let active : Map[BranchId, @runtime.Task[Unit]] = Map([])
  @runtime.with_task_group(group => {
    if deadline is Some(limit_at) {
      group.spawn_bg(no_wait=true, () => {
        let remaining = limit_at.remaining_ms()
        if remaining > 0 {
          @runtime.sleep(remaining)
        }
        emit(DeadlineReached)
      })
    }
    fn run_actions(actions : ReadOnlyArray[GatherAction]) -> Unit {
      for action in actions {
        match action {
          Launch(id) =>
            if deadline is Some(limit_at) && limit_at.expired() {
              emit(DeadlineReached)
            } else if payloads.get(id) is Some(payload) {
              let task = group.spawn(no_wait=true, () => {
                let mut sent = false
                defer (if !sent { emit(BranchCancelled(id)) })
                if deadline is Some(limit_at) && limit_at.expired() {
                  sent = true
                  emit(BranchExpired(id))
                  return
                }
                let outcome = invoke(id, payload, deadline)
                sent = true
                match outcome {
                  Ok(value) => emit(BranchSucceeded(id, value))
                  Err(err) => emit(BranchFailed(id, err))
                }
              })
              active[id] = task
            }
          CancelActive(cancel_ids) =>
            for id in cancel_ids {
              if active.get(id) is Some(task) {
                task.cancel()
                active.remove(id)
              }
            }
          Complete(_) => ()
        }
      }
    }

    let (started, initial_actions) = state.step(Start)
    state = started
    run_actions(initial_actions)
    while !state.is_settled() {
      let ev = events.get()
      match ev {
        BranchSucceeded(id, _)
        | BranchFailed(id, _)
        | BranchExpired(id)
        | BranchCancelled(id) => active.remove(id)
        _ => ()
      }
      let (next, actions) = state.step(ev)
      state = next
      run_actions(actions)
    }
  }) catch {
    _ => {
      let (cancelled, _) = state.step(CancelRequested)
      state = cancelled
    }
  }
  state.report()
}

///|
/// Scatter independent partitions across `map`, gather according to `policy`
/// and `deadline`, and fold succeeded outputs in original partition order using
/// the pure `reduce` function.
pub async fn[P, M, R, E] map_reduce(
  partitions : ReadOnlyArray[P],
  map~ : async (Int32, P, @workers.Deadline?) -> Result[M, E] noraise,
  reduce~ : (ReadOnlyArray[(Int32, M)]) -> R,
  policy~ : CompletionPolicy = All,
  limit? : FanOutLimit,
  deadline? : @workers.Deadline,
) -> MapReduceReport[R, M, E] raise CoordinationError {
  guard !partitions.is_empty() else { raise EmptyBranches }
  let branches : Array[Branch[(Int32, P)]] = []
  for i in 0..<partitions.length() {
    let id = BranchId::parse(i.to_string())
    branches.push({ id, payload: (i, partitions[i]), })
  }
  let report = scatter_gather(
    ReadOnlyArray::from_array(branches),
    invoke=async fn(_, pair, limit_at) -> Result[M, E] noraise {
      map(pair.0, pair.1, limit_at)
    },
    policy~,
    limit?,
    deadline?,
  )
  let succeeded : Array[(Int32, M)] = []
  let entries = report.entries()
  for i in 0..<entries.length() {
    if entries[i].outcome is Succeeded(value) {
      succeeded.push((i, value))
    }
  }
  { reduced: reduce(ReadOnlyArray::from_array(succeeded)), report, }
}
