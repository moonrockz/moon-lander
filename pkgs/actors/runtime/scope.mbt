///|
/// The owner of actor lifetimes. `scope` makes it. When the body of `scope`
/// returns, the scope cancels its live actors and waits for them to end.
pub struct Scope {
  /// Start a task that the scope owns. The result cancels the task.
  priv spawn_task : (async () -> Unit) -> () -> Unit
  priv mut open : Bool
  /// The names that live actors of this scope hold, with their addresses.
  priv names : Map[@policy.ActorName, ActorAddress]
  /// What runs when the body returns, such as ending subscriptions, by key.
  priv exits : Map[Int32, () -> Unit]
  priv mut last_exit : Int32
  /// The opt-in runtime event channel for this scope, if any.
  priv events : RuntimeEvents?
  /// The clock of every wait in this scope.
  priv clock : Clock
}

///|
/// Run `body` with a new scope. Actors that `body` starts belong to the scope.
/// When `body` returns, the scope stops accepting starts, cancels its live
/// actors and returns after they and their cleanup end. An actor that fails
/// fails the scope and cancels the other actors and `body`. With `events`, the
/// scope publishes lifecycle events to that channel; without it, it publishes
/// nothing. With `clock`, every time limit and timer of the scope uses that
/// test clock and not the real time. Child scopes of actors in this scope use
/// the same channel and clock.
pub async fn[X] scope(
  events? : RuntimeEvents,
  clock? : TestClock,
  body : async (Scope) -> X,
) -> X {
  let clock = match clock {
    Some(clock) => Test(clock)
    None => Real
  }
  scope_on(events, clock, body)
}

///|
/// `scope` with a channel and a clock that can come from a parent scope.
async fn[X] scope_on(
  events : RuntimeEvents?,
  clock : Clock,
  body : async (Scope) -> X,
) -> X {
  with_group(group => {
    let scope = {
      spawn_task: task => {
        let task = group.spawn(task, no_wait=true)
        clock.step()
        () => task.cancel()
      },
      open: true,
      names: Map([]),
      exits: Map([]),
      last_exit: 0,
      events,
      clock,
    }
    defer {
      scope.open = false
      let exits = scope.exits.values().collect()
      scope.exits.clear()
      for exit in exits {
        exit()
      }
    }
    body(scope)
  })
}

///|
/// A scope that accepts no start, for an actor that has no children.
fn Scope::closed() -> Scope {
  {
    spawn_task: _ => () => (),
    open: false,
    names: Map([]),
    exits: Map([]),
    last_exit: 0,
    events: None,
    clock: Real,
  }
}

///|
/// Run `exit` when the body returns. The result removes it again.
fn Scope::on_exit(self : Scope, exit : () -> Unit) -> () -> Unit {
  self.last_exit += 1
  let key = self.last_exit
  self.exits[key] = exit
  () => self.exits.remove(key)
}

///|
/// Reserve `name` and make the lifetime record of a new actor. The name stays
/// reserved until the actor and its cleanup end; then only this actor's
/// reservation is released.
fn Scope::begin(
  self : Scope,
  name : @policy.ActorName?,
  close_mailbox : () -> Unit,
) -> Lifetime raise ActorError {
  guard self.open else { raise ScopeClosed }
  if name is Some(name) && self.names.contains(name) {
    raise NameInUse(name)
  }
  let address = ActorAddress::next(name)
  if name is Some(name) {
    self.names[name] = address
  }
  Lifetime::new(address, close_mailbox, self.events, self.clock, () => {
    if name is Some(name) &&
      self.names.get(name) is Some(owner) &&
      owner == address {
      self.names.remove(name)
    }
  })
}

///|
/// Run `body` in a new task group and return its result. The task group of
/// `moonbitlang/core/async` gives no result, so this keeps the one of `body`.
async fn[X] with_group(body : async (@lander_runtime.TaskGroup) -> X) -> X {
  let result : Ref[X?] = { val: None, }
  @lander_runtime.with_task_group(group => result.val = Some(body(group)))
  result.val.unwrap()
}
