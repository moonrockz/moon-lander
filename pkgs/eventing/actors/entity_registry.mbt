///|
/// Monotonic identifier for a single caller request tracked by `EntityRegistry`.
#derive(Eq, Hash)
priv struct WaiterId {
  id : Int64
}

///|
/// Monotonic lifetime generation for one activation of a stream.
#derive(Eq, Hash)
priv struct Generation {
  id : Int64
}

///|
#derive(Eq, Hash)
priv struct StreamGeneration {
  stream_id : @eventing.StreamId
  generation : Generation
}

///|
#derive(Eq)
priv enum ManagerLifecycle {
  Running
  Stopping
  Stopped
}

///|
priv enum EntryState {
  /// Activation for `generation` is running outside the registry.
  Activating(generation~ : Generation, pending~ : Array[WaiterId])
  /// Actor for `generation` is live and ready to execute operations.
  Active(
    generation~ : Generation,
    in_flight~ : WaiterId?,
    pending~ : Array[WaiterId],
    idle_armed~ : Bool,
  )
  /// Actor for `generation` is draining or running cleanup before removal or
  /// reactivation.
  Retiring(generation~ : Generation, pending~ : Array[WaiterId])
}

///|
/// Pure side-effect commands returned by `EntityRegistry` transitions for the
/// actor shell to execute outside the registry.
priv enum RegistryAction {
  StartActivation(stream_id~ : @eventing.StreamId, generation~ : Generation)
  Dispatch(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    waiter_id~ : WaiterId,
  )
  ArmIdleTimer(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    delay~ : @lander_core.TimeLimit,
  )
  CancelIdleTimer(stream_id~ : @eventing.StreamId)
  RetireActor(stream_id~ : @eventing.StreamId, generation~ : Generation)
  CleanupObsoleteActor(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
  )
  RejectWaiter(waiter_id~ : WaiterId, error~ : EntityManagerError)
  NotifyShutdownComplete
}

///|
/// Pure state machine managing per-stream ownership, activation reservations,
/// bounded pending queues, generation-fenced idle timers, and graceful stop.
priv struct EntityRegistry {
  mut lifecycle : ManagerLifecycle
  mut next_generation : Int64
  max_pending_per_stream : MaxPendingPerStream
  max_concurrent_starts : MaxConcurrentStarts
  idle_policy : IdlePolicy
  entries : Map[@eventing.StreamId, EntryState]
  in_flight_starts : Map[StreamGeneration, Unit]
  in_flight_cleanups : Map[StreamGeneration, Unit]
}

///|
fn EntityRegistry::new(options : EntityManagerOptions) -> EntityRegistry {
  {
    lifecycle: ManagerLifecycle::Running,
    next_generation: 1L,
    max_pending_per_stream: options.max_pending_per_stream(),
    max_concurrent_starts: options.max_concurrent_starts(),
    idle_policy: options.idle_policy(),
    entries: Map([]),
    in_flight_starts: Map([]),
    in_flight_cleanups: Map([]),
  }
}

///|
fn EntityRegistry::allocate_generation(self : EntityRegistry) -> Generation {
  let id = self.next_generation
  self.next_generation += 1L
  { id, }
}

///|
fn EntityRegistry::active_start_count(self : EntityRegistry) -> Int32 {
  self.in_flight_starts.length()
}

///|
fn EntityRegistry::maybe_complete_shutdown(
  self : EntityRegistry,
  actions : Array[RegistryAction],
) -> Unit {
  if self.lifecycle == ManagerLifecycle::Stopping &&
    self.entries.is_empty() &&
    self.in_flight_starts.is_empty() &&
    self.in_flight_cleanups.is_empty() {
    self.lifecycle = ManagerLifecycle::Stopped
    actions.push(RegistryAction::NotifyShutdownComplete)
  }
}

///|
fn remove_waiter(pending : Array[WaiterId], waiter_id : WaiterId) -> Bool {
  for index, existing in pending {
    if existing == waiter_id {
      ignore(pending.remove(index))
      return true
    }
  }
  false
}

///|
/// Enqueue a new caller request for `stream_id`.
fn EntityRegistry::enqueue(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  waiter_id : WaiterId,
) -> Array[RegistryAction] {
  guard self.lifecycle == ManagerLifecycle::Running else {
    return [
      RegistryAction::RejectWaiter(
        waiter_id~,
        error=EntityManagerError::Stopped(stream_id~),
      ),
    ]
  }
  match self.entries.get(stream_id) {
    None => {
      if self.active_start_count() >= self.max_concurrent_starts.to_int() {
        return [
          RegistryAction::RejectWaiter(
            waiter_id~,
            error=EntityManagerError::CapacityReached(
              stream_id~,
              kind=EntityCapacityKind::ConcurrentStartsFull(
                limit=self.max_concurrent_starts,
              ),
            ),
          ),
        ]
      }
      let generation = self.allocate_generation()
      self.entries[stream_id] = EntryState::Activating(generation~, pending=[
        waiter_id,
      ])
      self.in_flight_starts[{ stream_id, generation, }] = ()
      [RegistryAction::StartActivation(stream_id~, generation~)]
    }
    Some(EntryState::Activating(generation~, pending~)) => {
      if pending.length() >= self.max_pending_per_stream.to_int() {
        return [
          RegistryAction::RejectWaiter(
            waiter_id~,
            error=EntityManagerError::CapacityReached(
              stream_id~,
              kind=EntityCapacityKind::PendingQueueFull(
                limit=self.max_pending_per_stream,
              ),
            ),
          ),
        ]
      }
      pending.push(waiter_id)
      self.entries[stream_id] = EntryState::Activating(generation~, pending~)
      []
    }
    Some(EntryState::Active(generation~, in_flight~, pending~, idle_armed~)) => {
      let actions : Array[RegistryAction] = []
      if idle_armed {
        actions.push(RegistryAction::CancelIdleTimer(stream_id~))
      }
      match in_flight {
        None => {
          self.entries[stream_id] = EntryState::Active(
            generation~,
            in_flight=Some(waiter_id),
            pending~,
            idle_armed=false,
          )
          actions.push(
            RegistryAction::Dispatch(stream_id~, generation~, waiter_id~),
          )
          actions
        }
        Some(_) => {
          if pending.length() >= self.max_pending_per_stream.to_int() {
            return [
              RegistryAction::RejectWaiter(
                waiter_id~,
                error=EntityManagerError::CapacityReached(
                  stream_id~,
                  kind=EntityCapacityKind::PendingQueueFull(
                    limit=self.max_pending_per_stream,
                  ),
                ),
              ),
            ]
          }
          pending.push(waiter_id)
          self.entries[stream_id] = EntryState::Active(
            generation~,
            in_flight~,
            pending~,
            idle_armed=false,
          )
          actions
        }
      }
    }
    Some(EntryState::Retiring(generation~, pending~)) => {
      if pending.length() >= self.max_pending_per_stream.to_int() {
        return [
          RegistryAction::RejectWaiter(
            waiter_id~,
            error=EntityManagerError::CapacityReached(
              stream_id~,
              kind=EntityCapacityKind::PendingQueueFull(
                limit=self.max_pending_per_stream,
              ),
            ),
          ),
        ]
      }
      pending.push(waiter_id)
      self.entries[stream_id] = EntryState::Retiring(generation~, pending~)
      []
    }
  }
}

///|
/// Remove a cancelled or timed-out waiter if it has not yet been admitted.
/// An already admitted (`in_flight`) waiter stays tracked until its internal
/// completion observer finishes.
fn EntityRegistry::cancel_waiter(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  waiter_id : WaiterId,
) -> Array[RegistryAction] {
  match self.entries.get(stream_id) {
    Some(EntryState::Activating(generation~, pending~)) => {
      ignore(remove_waiter(pending, waiter_id))
      self.entries[stream_id] = EntryState::Activating(generation~, pending~)
    }
    Some(EntryState::Active(generation~, in_flight~, pending~, idle_armed~)) => {
      ignore(remove_waiter(pending, waiter_id))
      self.entries[stream_id] = EntryState::Active(
        generation~,
        in_flight~,
        pending~,
        idle_armed~,
      )
    }
    Some(EntryState::Retiring(generation~, pending~)) => {
      ignore(remove_waiter(pending, waiter_id))
      self.entries[stream_id] = EntryState::Retiring(generation~, pending~)
    }
    None => ()
  }
  []
}

///|
/// Handle a completed activation outside the registry for `(stream_id, generation)`.
fn EntityRegistry::activation_succeeded(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
) -> Array[RegistryAction] {
  self.in_flight_starts.remove({ stream_id, generation, })
  let actions : Array[RegistryAction] = []
  guard self.lifecycle == ManagerLifecycle::Running else {
    self.in_flight_cleanups[{ stream_id, generation, }] = ()
    actions.push(RegistryAction::CleanupObsoleteActor(stream_id~, generation~))
    return actions
  }
  match self.entries.get(stream_id) {
    Some(EntryState::Activating(generation=current, pending~)) if current ==
      generation =>
      if pending.is_empty() {
        match self.idle_policy {
          IdlePolicy::RetireAfter(delay) => {
            self.entries[stream_id] = EntryState::Active(
              generation~,
              in_flight=None,
              pending=[],
              idle_armed=true,
            )
            actions.push(
              RegistryAction::ArmIdleTimer(stream_id~, generation~, delay~),
            )
          }
          IdlePolicy::KeepAlive =>
            self.entries[stream_id] = EntryState::Active(
              generation~,
              in_flight=None,
              pending=[],
              idle_armed=false,
            )
        }
      } else {
        let first = pending.remove(0)
        self.entries[stream_id] = EntryState::Active(
          generation~,
          in_flight=Some(first),
          pending~,
          idle_armed=false,
        )
        actions.push(
          RegistryAction::Dispatch(stream_id~, generation~, waiter_id=first),
        )
      }
    _ => {
      self.in_flight_cleanups[{ stream_id, generation, }] = ()
      actions.push(
        RegistryAction::CleanupObsoleteActor(stream_id~, generation~),
      )
    }
  }
  actions
}

///|
/// Handle a failed activation AFTER its cleanup has completed.
fn EntityRegistry::activation_failed(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
  error : EntityManagerError,
) -> Array[RegistryAction] {
  self.in_flight_starts.remove({ stream_id, generation, })
  let actions : Array[RegistryAction] = []
  if self.entries.get(stream_id)
    is Some(EntryState::Activating(generation=current, pending~)) &&
    current == generation {
    self.entries.remove(stream_id)
    for waiter_id in pending {
      actions.push(RegistryAction::RejectWaiter(waiter_id~, error~))
    }
  }
  self.maybe_complete_shutdown(actions)
  actions
}

///|
/// Handle completion of the in-flight operation for `(stream_id, generation)`.
fn EntityRegistry::operation_completed(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
  waiter_id : WaiterId,
) -> Array[RegistryAction] {
  let actions : Array[RegistryAction] = []
  guard self.entries.get(stream_id)
    is Some(
      EntryState::Active(
        generation=current,
        in_flight=Some(active_waiter),
        pending~,
        ..
      ),
    ) &&
    current == generation &&
    active_waiter == waiter_id else {
    return actions
  }
  if !pending.is_empty() {
    let next_waiter = pending.remove(0)
    self.entries[stream_id] = EntryState::Active(
      generation~,
      in_flight=Some(next_waiter),
      pending~,
      idle_armed=false,
    )
    actions.push(
      RegistryAction::Dispatch(stream_id~, generation~, waiter_id=next_waiter),
    )
  } else if self.lifecycle == ManagerLifecycle::Stopping {
    self.entries[stream_id] = EntryState::Retiring(generation~, pending=[])
    self.in_flight_cleanups[{ stream_id, generation, }] = ()
    actions.push(RegistryAction::RetireActor(stream_id~, generation~))
  } else {
    match self.idle_policy {
      IdlePolicy::RetireAfter(delay) => {
        self.entries[stream_id] = EntryState::Active(
          generation~,
          in_flight=None,
          pending=[],
          idle_armed=true,
        )
        actions.push(
          RegistryAction::ArmIdleTimer(stream_id~, generation~, delay~),
        )
      }
      IdlePolicy::KeepAlive =>
        self.entries[stream_id] = EntryState::Active(
          generation~,
          in_flight=None,
          pending=[],
          idle_armed=false,
        )
    }
  }
  actions
}

///|
/// Handle a terminal self-exit (for example `TerminalBehavior::StopAfterReply`)
/// AFTER the entity actor and its cleanup have joined.
fn EntityRegistry::actor_terminated(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
  waiter_id : WaiterId?,
  error : EntityManagerError?,
) -> Array[RegistryAction] {
  let actions : Array[RegistryAction] = []
  guard self.entries.get(stream_id)
    is Some(
      EntryState::Active(generation=current, in_flight~, pending~, idle_armed~),
    ) &&
    current == generation else {
    return actions
  }
  if waiter_id is Some(completed) &&
    in_flight is Some(active) &&
    active != completed {
    return actions
  }
  if idle_armed {
    actions.push(RegistryAction::CancelIdleTimer(stream_id~))
  }
  match error {
    Some(err) => {
      self.entries.remove(stream_id)
      for pending_waiter in pending {
        actions.push(
          RegistryAction::RejectWaiter(waiter_id=pending_waiter, error=err),
        )
      }
    }
    None =>
      if pending.is_empty() || self.lifecycle != ManagerLifecycle::Running {
        self.entries.remove(stream_id)
        for pending_waiter in pending {
          actions.push(
            RegistryAction::RejectWaiter(
              waiter_id=pending_waiter,
              error=EntityManagerError::Stopped(stream_id~),
            ),
          )
        }
      } else if self.active_start_count() >= self.max_concurrent_starts.to_int() {
        self.entries.remove(stream_id)
        let cap_err = EntityManagerError::CapacityReached(
          stream_id~,
          kind=EntityCapacityKind::ConcurrentStartsFull(
            limit=self.max_concurrent_starts,
          ),
        )
        for pending_waiter in pending {
          actions.push(
            RegistryAction::RejectWaiter(
              waiter_id=pending_waiter,
              error=cap_err,
            ),
          )
        }
      } else {
        let next_gen = self.allocate_generation()
        self.entries[stream_id] = EntryState::Activating(
          generation=next_gen,
          pending~,
        )
        self.in_flight_starts[{ stream_id, generation: next_gen, }] = ()
        actions.push(
          RegistryAction::StartActivation(stream_id~, generation=next_gen),
        )
      }
  }
  self.maybe_complete_shutdown(actions)
  actions
}

///|
/// Re-queue a waiter at the head of `pending` when dispatch raced with a clean
/// actor termination, then transition the entry to clean reactivation once
/// joined.
fn EntityRegistry::dispatch_closed(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
  waiter_id : WaiterId,
) -> Array[RegistryAction] {
  guard self.entries.get(stream_id)
    is Some(
      EntryState::Active(
        generation=current,
        in_flight=Some(active_waiter),
        pending~,
        idle_armed~,
      ),
    ) &&
    current == generation &&
    active_waiter == waiter_id else {
    return []
  }
  pending.insert(0, waiter_id)
  self.entries[stream_id] = EntryState::Active(
    generation~,
    in_flight=None,
    pending~,
    idle_armed~,
  )
  self.actor_terminated(stream_id, generation, None, None)
}

///|
/// Handle an idle timer firing for `(stream_id, generation)`. Stale timers or
/// entities with pending or in-flight work are ignored.
fn EntityRegistry::idle_timer_fired(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
) -> Array[RegistryAction] {
  guard self.lifecycle == ManagerLifecycle::Running else { return [] }
  guard self.entries.get(stream_id)
    is Some(
      EntryState::Active(
        generation=current,
        in_flight=None,
        pending~,
        idle_armed=true,
      ),
    ) &&
    current == generation &&
    pending.is_empty() else {
    return []
  }
  self.entries[stream_id] = EntryState::Retiring(generation~, pending=[])
  self.in_flight_cleanups[{ stream_id, generation, }] = ()
  [RegistryAction::RetireActor(stream_id~, generation~)]
}

///|
/// Handle completion of retirement or obsolete-actor cleanup for
/// `(stream_id, generation)`.
fn EntityRegistry::retirement_completed(
  self : EntityRegistry,
  stream_id : @eventing.StreamId,
  generation : Generation,
  error : EntityManagerError?,
) -> Array[RegistryAction] {
  self.in_flight_cleanups.remove({ stream_id, generation, })
  let actions : Array[RegistryAction] = []
  if self.entries.get(stream_id)
    is Some(EntryState::Retiring(generation=current, pending~)) &&
    current == generation {
    match error {
      Some(err) => {
        self.entries.remove(stream_id)
        for waiter_id in pending {
          actions.push(RegistryAction::RejectWaiter(waiter_id~, error=err))
        }
      }
      None =>
        if self.lifecycle != ManagerLifecycle::Running || pending.is_empty() {
          self.entries.remove(stream_id)
          for waiter_id in pending {
            actions.push(
              RegistryAction::RejectWaiter(
                waiter_id~,
                error=EntityManagerError::Stopped(stream_id~),
              ),
            )
          }
        } else if self.active_start_count() >=
          self.max_concurrent_starts.to_int() {
          self.entries.remove(stream_id)
          let cap_err = EntityManagerError::CapacityReached(
            stream_id~,
            kind=EntityCapacityKind::ConcurrentStartsFull(
              limit=self.max_concurrent_starts,
            ),
          )
          for waiter_id in pending {
            actions.push(
              RegistryAction::RejectWaiter(waiter_id~, error=cap_err),
            )
          }
        } else {
          let next_gen = self.allocate_generation()
          self.entries[stream_id] = EntryState::Activating(
            generation=next_gen,
            pending~,
          )
          self.in_flight_starts[{ stream_id, generation: next_gen, }] = ()
          actions.push(
            RegistryAction::StartActivation(stream_id~, generation=next_gen),
          )
        }
    }
  }
  self.maybe_complete_shutdown(actions)
  actions
}

///|
/// Begin graceful shutdown: close ingress, release startup and retirement
/// waiters immediately, drain admitted work on active entities, and retire idle
/// actors.
fn EntityRegistry::begin_stop(self : EntityRegistry) -> Array[RegistryAction] {
  match self.lifecycle {
    ManagerLifecycle::Stopped => return [RegistryAction::NotifyShutdownComplete]
    ManagerLifecycle::Stopping => return []
    ManagerLifecycle::Running => ()
  }
  self.lifecycle = ManagerLifecycle::Stopping
  let actions : Array[RegistryAction] = []
  let snapshot : Array[(@eventing.StreamId, EntryState)] = []
  self.entries.each((stream_id, state) => snapshot.push((stream_id, state)))
  for entry in snapshot {
    let (stream_id, state) = entry
    match state {
      EntryState::Activating(pending~, ..) => {
        self.entries.remove(stream_id)
        for waiter_id in pending {
          actions.push(
            RegistryAction::RejectWaiter(
              waiter_id~,
              error=EntityManagerError::Stopped(stream_id~),
            ),
          )
        }
      }
      EntryState::Retiring(generation~, pending~) => {
        for waiter_id in pending {
          actions.push(
            RegistryAction::RejectWaiter(
              waiter_id~,
              error=EntityManagerError::Stopped(stream_id~),
            ),
          )
        }
        self.entries[stream_id] = EntryState::Retiring(generation~, pending=[])
      }
      EntryState::Active(generation~, in_flight~, pending~, idle_armed~) => {
        if idle_armed {
          actions.push(RegistryAction::CancelIdleTimer(stream_id~))
        }
        if in_flight is None && pending.is_empty() {
          self.entries[stream_id] = EntryState::Retiring(generation~, pending=[])
          self.in_flight_cleanups[{ stream_id, generation, }] = ()
          actions.push(RegistryAction::RetireActor(stream_id~, generation~))
        } else {
          self.entries[stream_id] = EntryState::Active(
            generation~,
            in_flight~,
            pending~,
            idle_armed=false,
          )
        }
      }
    }
  }
  self.maybe_complete_shutdown(actions)
  actions
}
