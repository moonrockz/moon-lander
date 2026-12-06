// The coordination values of the contract on the kernel engine: Mutex, Cond,
// Semaphore and Queue. Each wait goes through the one wait function of the
// engine, so a cancelled waiter leaves its wait list.

///|
/// One stored wake-up of a wait list. A cancelled wait marks its entry dead.
priv struct WaitEntry[T] {
  mut dead : Bool
  wake : (T) -> Unit
}

///|
/// A first-in, first-out list of wake-ups. Dead entries do not count.
priv struct WaitList[T] {
  entries : Array[WaitEntry[T]]
}

///|
fn[T] WaitList::new() -> WaitList[T] {
  { entries: [], }
}

///|
/// Store `wake` and give back the abandon step that marks it dead.
fn[T] WaitList::add(self : WaitList[T], wake : (T) -> Unit) -> () -> Unit {
  let entry : WaitEntry[T] = { dead: false, wake, }
  self.entries.push(entry)
  () => entry.dead = true
}

///|
/// Take the first live wake-up, or `None` when none waits.
fn[T] WaitList::take(self : WaitList[T]) -> ((T) -> Unit)? {
  while self.entries.length() > 0 {
    let entry = self.entries[0]
    ignore(self.entries.remove(0))
    if !entry.dead {
      return Some(entry.wake)
    }
  }
  None
}

///|
/// Wake every live waiter with `value`, in wait order, and clear the list.
fn[T] WaitList::wake_all(self : WaitList[T], value : T) -> Unit {
  for ;; {
    match self.take() {
      Some(wake) => wake(value)
      None => break
    }
  }
}

///|
/// A mutual-exclusion lock. A release passes the lock to the first waiter.
struct Mutex {
  mut locked : Bool
  waiters : WaitList[Unit]
}

///|
/// A new, open mutex.
pub fn Mutex::Mutex() -> Mutex {
  { locked: false, waiters: WaitList::new(), }
}

///|
/// Wait until the mutex is free and take it.
pub async fn Mutex::acquire(self : Mutex) -> Unit noraise {
  engine_wait(
    () => {
      if self.locked {
        None
      } else {
        self.locked = true
        Some(())
      }
    },
    wake => self.waiters.add(wake),
  )
}

///|
/// Release the mutex. When a task waits, the lock passes to the first
/// waiter.
pub fn Mutex::release(self : Mutex) -> Unit {
  match self.waiters.take() {
    Some(wake) => wake(())
    None => self.locked = false
  }
}

///|
/// Take the mutex when it is free, without a wait.
pub fn Mutex::try_acquire(self : Mutex) -> Bool {
  if self.locked {
    false
  } else {
    self.locked = true
    true
  }
}

///|
/// A condition: tasks wait, `signal` wakes the first waiter and `broadcast`
/// wakes all waiters.
struct Cond {
  waiters : WaitList[Unit]
}

///|
/// A new condition with no waiter.
pub fn Cond::Cond() -> Cond {
  { waiters: WaitList::new(), }
}

///|
/// Wait for a signal or a broadcast.
pub async fn Cond::wait(self : Cond) -> Unit noraise {
  engine_wait(() => None, wake => self.waiters.add(wake))
}

///|
/// Wake the first waiter, in wait order.
pub fn Cond::signal(self : Cond) -> Unit {
  match self.waiters.take() {
    Some(wake) => wake(())
    None => ()
  }
}

///|
/// Wake every waiter, in wait order.
pub fn Cond::broadcast(self : Cond) -> Unit {
  self.waiters.wake_all(())
}

///|
/// A counted permit. A release passes a permit to the first waiter.
struct Semaphore {
  mut value : Int32
  max : Int32
  waiters : WaitList[Unit]
}

///|
/// A new semaphore with `max` permits. `initial_value` sets the free permits
/// at the start; without it, all permits are free.
pub fn Semaphore::Semaphore(max : Int32, initial_value? : Int32) -> Semaphore {
  let start = match initial_value {
    Some(value) => value
    None => max
  }
  { value: start, max, waiters: WaitList::new(), }
}

///|
/// Wait for a free permit and take it.
pub async fn Semaphore::acquire(self : Semaphore) -> Unit noraise {
  engine_wait(
    () => {
      if self.value > 0 {
        self.value -= 1
        Some(())
      } else {
        None
      }
    },
    wake => self.waiters.add(wake),
  )
}

///|
/// Give a permit back. When a task waits, the permit passes to the first
/// waiter.
pub fn Semaphore::release(self : Semaphore) -> Unit {
  match self.waiters.take() {
    Some(wake) => wake(())
    None => if self.value < self.max { self.value += 1 }
  }
}

///|
/// Take a free permit without a wait.
pub fn Semaphore::try_acquire(self : Semaphore) -> Bool {
  if self.value > 0 {
    self.value -= 1
    true
  } else {
    false
  }
}

///|
/// What a queue does when a put finds it full.
pub(all) enum Kind {
  /// The queue grows without a limit.
  Unbounded
  /// `put` waits when the queue holds this count of items.
  Blocking(Int32)
  /// A put into a full queue drops the oldest item.
  DiscardOldest(Int32)
  /// A put into a full queue drops the new item.
  DiscardLatest(Int32)
}

///|
/// The failure of a get or a put on a closed queue, when `close` got no
/// other error.
pub suberror QueueAlreadyClosed

///|
/// A first-in, first-out queue of items between tasks.
struct Queue[X] {
  kind : Kind
  items : Array[X]
  getters : WaitList[Result[X, Error]]
  putters : Array[PendingPut[X]]
  mut closed : Error?
}

///|
/// A put that waits on a full blocking queue. It holds its item, so a get
/// can take the item at once, also from a queue with no free place.
priv struct PendingPut[X] {
  item : X
  wake : (Result[Unit, Error]) -> Unit
  mut dead : Bool
}

///|
/// A new, open queue. `kind` sets what a put into a full queue does.
pub fn[X] Queue::Queue(kind~ : Kind) -> Queue[X] {
  { kind, items: [], getters: WaitList::new(), putters: [], closed: None, }
}

///|
/// Take the first live waiting put, or `None` when none waits.
fn[X] Queue::take_putter(self : Queue[X]) -> PendingPut[X]? {
  while self.putters.length() > 0 {
    let put = self.putters.remove(0)
    if !put.dead {
      return Some(put)
    }
  }
  None
}

///|
/// Take the first item without a wait, or report why the queue gives none.
/// The item of the first waiting put moves into the freed place. With no
/// stored item, the get takes the item of a waiting put directly, as the
/// `try_get` of core async does, so a queue of zero capacity hands over.
fn[X] Queue::take_item(self : Queue[X]) -> Result[X, Error]? {
  let waiting = self.take_putter()
  if self.items.length() > 0 {
    let item = self.items.remove(0)
    if waiting is Some(put) {
      self.items.push(put.item)
      (put.wake)(Ok(()))
    }
    return Some(Ok(item))
  }
  if waiting is Some(put) {
    (put.wake)(Ok(()))
    return Some(Ok(put.item))
  }
  match self.closed {
    Some(error) => Some(Err(error))
    None => None
  }
}

///|
/// Accept `item` without a wait, or report why the queue cannot. `None`
/// means that the queue is full: a put waits on a blocking queue. With
/// `discard`, a full discarding queue applies its discard rule, as `put`
/// does. Without it, a full queue of each kind gives `None`, as `try_put`
/// does in core async.
fn[X] Queue::offer(
  self : Queue[X],
  item : X,
  discard~ : Bool,
) -> Result[Unit, Error]? {
  if self.closed is Some(error) {
    return Some(Err(error))
  }
  match self.getters.take() {
    Some(wake) => {
      wake(Ok(item))
      return Some(Ok(()))
    }
    None => ()
  }
  match self.kind {
    Unbounded => {
      self.items.push(item)
      Some(Ok(()))
    }
    Blocking(limit) | DiscardOldest(limit) | DiscardLatest(limit) if self.items.length() <
      limit => {
      self.items.push(item)
      Some(Ok(()))
    }
    Blocking(_) => None
    DiscardOldest(_) | DiscardLatest(_) if !discard => None
    DiscardOldest(limit) => {
      self.items.push(item)
      while self.items.length() > limit {
        ignore(self.items.remove(0))
      }
      Some(Ok(()))
    }
    DiscardLatest(limit) => {
      if self.items.length() < limit {
        self.items.push(item)
      }
      Some(Ok(()))
    }
  }
}

///|
/// Wait for an item and take it. On a closed, empty queue the wait raises
/// the close error.
pub async fn[X] Queue::get(self : Queue[X]) -> X {
  match engine_wait(() => self.take_item(), wake => self.getters.add(wake)) {
    Ok(item) => item
    Err(error) => raise error
  }
}

///|
/// Take the first item without a wait. On a closed, empty queue the call
/// raises the close error.
pub fn[X] Queue::try_get(self : Queue[X]) -> X? raise {
  match self.take_item() {
    Some(Ok(item)) => Some(item)
    Some(Err(error)) => raise error
    None => None
  }
}

///|
/// Add `item`. On a full blocking queue the put waits for a free place. On a
/// closed queue the put raises the close error.
pub async fn[X] Queue::put(self : Queue[X], item : X) -> Unit {
  let outcome = engine_wait(() => self.offer(item, discard=true), wake => {
    let put = { item, wake, dead: false, }
    self.putters.push(put)
    () => put.dead = true
  })
  match outcome {
    Ok(_) => ()
    Err(error) => raise error
  }
}

///|
/// Add `item` without a wait. The result is false when a full queue of any
/// kind cannot take it; a full discarding queue then keeps its items. On a
/// closed queue the call raises the close error.
pub fn[X] Queue::try_put(self : Queue[X], item : X) -> Bool raise {
  match self.offer(item, discard=false) {
    Some(Ok(_)) => true
    Some(Err(error)) => raise error
    None => false
  }
}

///|
/// Close the queue. Waiting getters and putters get `error`, or
/// `QueueAlreadyClosed` without one. `clear` also drops the stored items.
pub fn[X] Queue::close(
  self : Queue[X],
  error? : Error,
  clear~ : Bool = false,
) -> Unit {
  if self.closed is Some(_) {
    return
  }
  let failure : Error = match error {
    Some(given) => given
    None => QueueAlreadyClosed
  }
  self.closed = Some(failure)
  if clear {
    self.items.clear()
  }
  self.getters.wake_all(Err(failure))
  while self.take_putter() is Some(put) {
    (put.wake)(Err(failure))
  }
}
