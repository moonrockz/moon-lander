///|
/// One queued worker call with its dispatch priority.
#derive(Eq, Debug)
pub(all) struct QueuedCall {
  call_id : CallId
  priority : CallPriority
}

///|
/// New items go on the rear stack. Reverse it only when the front is empty.
/// In a linear history each item moves to the front at most once.
#derive(Debug)
priv struct Tier {
  front : @list.List[CallId]
  rear : @list.List[CallId]
}

///|
fn Tier::empty() -> Tier {
  { front: @list.List([]), rear: @list.List([]), }
}

///|
fn Tier::enqueue(self : Tier, id : CallId) -> Tier {
  { ..self, rear: @list.cons(id, self.rear), }
}

///|
fn Tier::dequeue(self : Tier) -> (CallId, Tier)? {
  match self.front {
    More(id, tail~) => Some((id, { ..self, front: tail, }))
    Empty =>
      match self.rear.rev() {
        Empty => None
        More(id, tail~) => Some((id, { front: tail, rear: @list.List([]), }))
      }
  }
}

///|
fn Tier::remove(self : Tier, id : CallId) -> Tier {
  {
    front: self.front.filter(x => x != id),
    rear: self.rear.filter(x => x != id),
  }
}

///|
fn Tier::length(self : Tier) -> Int32 {
  self.front.length() + self.rear.length()
}

///|
fn Tier::is_empty(self : Tier) -> Bool {
  self.front is Empty && self.rear is Empty
}

///|
/// The immutable waiting calls of one slot. Each priority has its own FIFO.
#derive(Debug)
pub struct PriorityCallQueue {
  priv interactive : Tier
  priv batch : Tier
}

///|
pub impl Eq for PriorityCallQueue with fn equal(self, other) {
  self.drain_all().0 == other.drain_all().0
}

///|
/// Creates an empty `PriorityCallQueue`.
pub fn PriorityCallQueue::empty() -> PriorityCallQueue {
  { interactive: Tier::empty(), batch: Tier::empty(), }
}

///|
/// True when no calls are waiting in either tier.
pub fn PriorityCallQueue::is_empty(self : PriorityCallQueue) -> Bool {
  self.interactive.is_empty() && self.batch.is_empty()
}

///|
/// Total number of queued calls across both tiers.
pub fn PriorityCallQueue::length(self : PriorityCallQueue) -> Int32 {
  self.interactive.length() + self.batch.length()
}

///|
/// Returns a new queue with `call_id` appended to its priority tier.
pub fn PriorityCallQueue::enqueue(
  self : PriorityCallQueue,
  call_id : CallId,
  priority : CallPriority,
) -> PriorityCallQueue {
  match priority {
    Interactive => { ..self, interactive: self.interactive.enqueue(call_id), }
    Batch => { ..self, batch: self.batch.enqueue(call_id), }
  }
}

///|
/// Remove the first call in dispatch order, if any.
pub fn PriorityCallQueue::dequeue(
  self : PriorityCallQueue,
) -> (QueuedCall?, PriorityCallQueue) {
  if self.interactive.dequeue() is Some((id, rest)) {
    (
      Some({ call_id: id, priority: Interactive, }),
      { ..self, interactive: rest, },
    )
  } else if self.batch.dequeue() is Some((id, rest)) {
    (Some({ call_id: id, priority: Batch, }), { ..self, batch: rest, })
  } else {
    (None, self)
  }
}

///|
/// Remove waiting calls by identifier. Active calls are outside this queue.
pub fn PriorityCallQueue::remove(
  self : PriorityCallQueue,
  id : CallId,
) -> (Bool, PriorityCallQueue) {
  let next : PriorityCallQueue = {
    interactive: self.interactive.remove(id),
    batch: self.batch.remove(id),
  }
  (next.length() != self.length(), next)
}

///|
/// Collect all calls in dispatch order and give a fresh empty queue.
pub fn PriorityCallQueue::drain_all(
  self : PriorityCallQueue,
) -> (ReadOnlyArray[QueuedCall], PriorityCallQueue) {
  let out = []
  for queue = self {
    match queue.dequeue() {
      (Some(item), rest) => {
        out.push(item)
        continue rest
      }
      (None, _) => break
    }
  }
  (ReadOnlyArray::from_array(out), PriorityCallQueue::empty())
}

///|
pub extend QueuedCall with Eq::{not_equal, equal}

///|
pub extend QueuedCall with @debug.Debug::{to_repr}

///|
pub extend PriorityCallQueue with Eq::{not_equal, equal}

///|
pub extend PriorityCallQueue with @debug.Debug::{to_repr}
