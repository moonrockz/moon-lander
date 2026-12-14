///|
/// Select in fixed order or compute a stable unsigned hash from a request.
/// Changing the slot count can remap any key.
pub(all) enum Routing[M] {
  RoundRobin
  Keyed((M) -> UInt64)
}

///|
/// A valid index into a fixed set of workers.
#derive(Eq, Debug)
pub struct Slot {
  priv index : Int32
}

///|
/// The zero-based ordinal of this slot.
pub fn Slot::to_int(self : Slot) -> Int32 {
  self.index
}

///|
/// Map an unsigned hash to a slot in this pool.
pub fn PoolSize::slot(self : PoolSize, hash : UInt64) -> Slot {
  { index: (hash % self.to_int().to_uint64()).to_int(), }
}

///|
priv struct Selector[M] {
  routing : Routing[M]
  size : PoolSize
  mut cursor : Int32
}

///|
/// Advance before the first wait, including for rejected attempts.
fn[M] Selector::select(self : Selector[M], message : M) -> Slot {
  if self.size.to_int() == 1 {
    return { index: 0, }
  }
  match self.routing {
    RoundRobin => {
      let index = self.cursor
      self.cursor = (index + 1) % self.size.to_int()
      { index, }
    }
    Keyed(hash) => self.size.slot(hash(message))
  }
}

///|
/// A fixed, ordered group of existing actors. The caller retains ownership.
pub struct Router[M] {
  priv members : ReadOnlyArray[@actors.ActorRef[M]]
  priv selector : Selector[M]
}

///|
/// Create a group of one to 64 members. Repeated entries get repeated turns.
pub fn[M] Router::Router(
  members : ReadOnlyArray[@actors.ActorRef[M]],
  routing~ : Routing[M] = RoundRobin,
) -> Router[M] raise WorkerConfigError {
  let size = PoolSize(members.length())
  { members, selector: { size, routing, cursor: 0, }, }
}

///|
/// Send to one member. A full member suspends only this caller.
pub async fn[M] Router::send(
  self : Router[M],
  message : M,
) -> Unit raise @actors.ActorError {
  self.members[self.selector.select(message).index].send(message)
}

///|
/// Attempt one admission. Never redirect a rejected send.
pub fn[M] Router::try_send(self : Router[M], message : M) -> @policy.Admission {
  self.members[self.selector.select(message).index].try_send(message)
}

///|
/// Send a request once. The selected member owns admission and reply.
pub async fn[M, R] Router::ask(
  self : Router[M],
  build : (@actors.Reply[R]) -> M,
  timeout~ : @actors.WaitPolicy = @actors.WaitPolicy::default(),
) -> R {
  @actors.ask_selected(
    message => self.members[self.selector.select(message).index],
    build,
    timeout~,
  )
}
