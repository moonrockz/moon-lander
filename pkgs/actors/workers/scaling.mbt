///|
/// Keep one wake-up for the earliest of backoff, growth and retirement.
priv struct WakeUp {
  mut delay : Int64?
}

///|
fn WakeUp::after(self : WakeUp, delay : Int64) -> Unit {
  if delay > 0L &&
    (self.delay is None || (self.delay is Some(previous) && delay < previous)) {
    self.delay = Some(delay)
  }
}

///|
fn[Q, R] MemberSlot::delay(self : MemberSlot[Q, R]) -> Int64 {
  guard self.supervisor.available_at() is Some(at) else { return 0L }
  at.to_int64() - (self.worker.now)().to_int64()
}

///|
fn[Q, R] MemberSlot::starting(self : MemberSlot[Q, R]) -> Bool {
  self.warming || self.supervisor.state() is Starting
}

///|
fn[Q, R] ManagedPool::prepare(
  self : ManagedPool[Q, R],
  lane : MemberSlot[Q, R],
  group : @runtime.TaskGroup,
) -> Unit {
  if lane.starting() ||
    lane.current is Some(_) ||
    lane.worker.session is Some(_) ||
    lane.supervisor.state() is IdleRetiring {
    return
  }
  lane.warming = true
  let worker = lane.worker
  if worker.target is None {
    worker.changed = Some((supervisor, event) => {
      self.changed(lane, supervisor, event)
    })
    group.spawn_bg(no_wait=true, () => worker.run())
  } else {
    worker.push(Prepare)
  }
}

///|
fn[Q, R] ManagedPool::reconcile(
  self : ManagedPool[Q, R],
  group : @runtime.TaskGroup,
) -> Unit {
  if self.timer is Some(timer) {
    timer.cancel()
    self.timer = None
  }
  let wake : WakeUp = { delay: None, }
  self.queue.retain(item => {
    if item.finished || item.started is Some(_) {
      return false
    }
    item.prune()
    !item.recipients.is_empty()
  })
  for priority in [CallPriority::Interactive, Batch] {
    for item in self.queue {
      if !item.reserved && item.priority == priority {
        self.offer(item)
      }
    }
  }
  let mut unmatched = 0
  for item in self.queue {
    if item.reserved {
      continue
    }
    guard item.owner is Some(id) else {
      unmatched += 1
      continue
    }
    let lane = self.members[id.index]
    let delay = lane.delay()
    if delay <= 0L {
      self.prepare(lane, group)
    } else if lane.supervisor.state() is Escalated {
      item.finish(Err(RestartBudgetExhausted))
    } else {
      wake.after(delay)
    }
  }
  if unmatched > 0 {
    let mut exhausted = 0
    for id in self.ids {
      if self.members[id.index].starting() {
        unmatched -= 1
      }
    }
    for id in self.ids {
      if unmatched <= 0 {
        break
      }
      let lane = self.members[id.index]
      if lane.current is Some(_) ||
        lane.starting() ||
        lane.worker.session is Some(_) ||
        lane.supervisor.state() is IdleRetiring {
        continue
      }
      let delay = lane.delay()
      if delay <= 0L {
        self.prepare(lane, group)
        unmatched -= 1
      } else if lane.supervisor.state() is Escalated {
        exhausted += 1
      } else {
        wake.after(delay)
      }
    }
    if exhausted == self.ids.length() {
      for item in self.queue {
        if !item.reserved {
          item.finish(Err(RestartBudgetExhausted))
        }
      }
    }
  }
  if self.sizing is Elastic(policy) {
    self.resize(policy, group, wake)
  }
  if wake.delay is Some(delay) {
    let millis = if delay > 2147483647L { 2147483647 } else { delay.to_int() }
    self.timer = Some(
      group.spawn(no_wait=true, () => {
        @runtime.sleep(millis)
        self.wake()
      }),
    )
  }
}

///|
/// Only sustained contention can justify a new slot. An unavailable
/// session without competing work is left to its own restart policy.
fn[Q, R] ManagedPool::pressure(
  self : ManagedPool[Q, R],
  policy : ElasticPolicy,
  candidate : Slot,
) -> WorkerTime? {
  match self.dispatch {
    FirstAvailable => {
      for id in self.ids {
        if self.members[id.index].current is None {
          return None
        }
      }
      for item in self.queue {
        if !item.reserved && !item.finished {
          return Some(WorkerTime(item.submitted))
        }
      }
    }
    Keyed(hash, same) => {
      // A slow first Hello must not stall all independent keys. Compare
      // cold calls with the first live request waiting for that owner.
      let cold : Map[Int32, WorkItem[Q, R]] = Map([])
      for item in self.queue {
        if item.reserved || item.finished {
          continue
        }
        guard item.owner is Some(owner) else { continue }
        let lane = self.members[owner.index]
        let other = match lane.current {
          Some(active) => active
          None if lane.starting() => {
            guard cold.get(owner.index) is Some(first) else {
              cold[owner.index] = item
              continue
            }
            first
          }
          None => continue
        }
        if !same(item.request, other.request) &&
          policy.separates(
            candidate~,
            owner~,
            waiting_hash=hash(item.request),
            other_hash=hash(other.request),
          ) {
          return Some(WorkerTime(item.submitted))
        }
      }
    }
  }
  None
}

///|
/// Publish membership and move every unstarted entry in one non-suspending
/// turn. Retain its position, permit and deadline. Reservations remain fenced
/// on their original slot until settlement or a definite refusal.
fn[Q, R] ManagedPool::publish(
  self : ManagedPool[Q, R],
  now : WorkerTime,
  event : PoolEvent,
) -> Unit {
  self.ids = self.members
    .filter(lane => lane.state is Member)
    .map(lane => lane.worker.slot_index)
  self.revision += 1L
  self.resized = Some(now)
  for item in self.queue {
    if item.started is None {
      let destination = self.owner(item.request)
      if item.owner != destination {
        item.owner = destination
        self.emit(Handoff)
      }
    }
  }
  self.emit(event)
  self.wake()
}

///|
fn[Q, R] ManagedPool::resize(
  self : ManagedPool[Q, R],
  policy : ElasticPolicy,
  group : @runtime.TaskGroup,
  wake : WakeUp,
) -> Unit {
  let now = WorkerTime(@runtime.now())
  let count = self.ids.length()
  let resized_at = self.resized
  for lane in self.members {
    if lane.state is Leaving {
      return
    }
    if lane.state is Joining {
      let id = lane.worker.slot_index
      if lane.credit is Some(_) && lane.worker.session is Some(_) {
        if self.pressure(policy, id) is Some(_) {
          lane.state = Member
          self.publish(now, Grew(id))
        } else {
          lane.state = Leaving
          lane.credit = None
          lane.worker.push(Retire)
        }
      } else if lane.delay() > 0L {
        lane.state = Outside
        self.resized = Some(now)
        self.wake()
      } else {
        self.prepare(lane, group)
      }
      return
    }
  }
  if count < policy.maximum().to_int() {
    for lane in self.members {
      guard lane.state is Outside &&
        self.pressure(policy, lane.worker.slot_index) is Some(waiting_since) else {
        continue
      }
      let delay = lane.delay()
      if delay > 0L {
        wake.after(delay)
        continue
      }
      if policy.can_grow(count~, now~, waiting_since~, resized_at~) {
        lane.state = Joining
        self.prepare(lane, group)
        return
      }
      wake.after(
        policy
        .next_change(since=waiting_since, resized_at~, growing=true)
        .to_int64() -
        now.to_int64(),
      )
    }
  }
  if count <= policy.minimum().to_int() {
    return
  }
  let mut longest : MemberSlot[Q, R]? = None
  for id in self.ids {
    let lane = self.members[id.index]
    if lane.current is Some(_) ||
      lane.starting() ||
      lane.supervisor.state() is IdleRetiring {
      continue
    }
    if self.queue.any(item => {
        !item.finished && (item.owner is None || item.owner == Some(id))
      }) {
      lane.idle = now
      continue
    }
    if longest is Some(earlier) &&
      earlier.idle.to_int64() <= lane.idle.to_int64() {
      continue
    }
    longest = Some(lane)
  }
  guard longest is Some(lane) else { return }
  if policy.can_retire(count~, now~, idle_since=lane.idle, resized_at~) {
    lane.credit = None
    if lane.worker.session is Some(_) {
      lane.state = Leaving
      lane.worker.push(Retire)
    } else {
      lane.state = Outside
    }
    self.publish(now, Removed(lane.worker.slot_index))
  } else {
    wake.after(
      policy.next_change(since=lane.idle, resized_at~, growing=false).to_int64() -
      now.to_int64(),
    )
  }
}
