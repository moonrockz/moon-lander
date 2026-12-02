///|
priv struct Entry {
  user : @signalr.UserId?
  groups : @hashset.HashSet[@signalr.GroupName]
}

///|
/// The open connections of a hub with their users and groups. The value is
/// immutable and does no I/O, so a test checks the addressing with no actor. A
/// group exists while it has a connection.
pub struct Membership {
  priv connections : @hashmap.HashMap[@signalr.ConnectionId, Entry]
  priv groups : @hashmap.HashMap[
    @signalr.GroupName,
    @hashset.HashSet[@signalr.ConnectionId],
  ]
  priv users : @hashmap.HashMap[
    @signalr.UserId,
    @hashset.HashSet[@signalr.ConnectionId],
  ]
}

///|
/// No connections.
pub fn Membership::empty() -> Membership {
  {
    connections: @hashmap.HashMap::empty(),
    groups: @hashmap.HashMap::empty(),
    users: @hashmap.HashMap::empty(),
  }
}

///|
/// Add `id` to the set of `key`.
fn[K : Eq + Hash] put(
  map : @hashmap.HashMap[K, @hashset.HashSet[@signalr.ConnectionId]],
  key : K,
  id : @signalr.ConnectionId,
) -> @hashmap.HashMap[K, @hashset.HashSet[@signalr.ConnectionId]] {
  let set = map.get(key).unwrap_or(@hashset.HashSet::empty())
  map.insert(key, set.insert(id))
}

///|
/// Remove `id` from the set of `key`, and an empty set from the map.
fn[K : Eq + Hash] take(
  map : @hashmap.HashMap[K, @hashset.HashSet[@signalr.ConnectionId]],
  key : K,
  id : @signalr.ConnectionId,
) -> @hashmap.HashMap[K, @hashset.HashSet[@signalr.ConnectionId]] {
  guard map.get(key) is Some(set) else { return map }
  let set = set.remove(id)
  if set.is_empty() {
    map.remove(key)
  } else {
    map.insert(key, set)
  }
}

///|
/// Add an open connection with the user of its identity.
pub fn Membership::connect(
  self : Membership,
  id : @signalr.ConnectionId,
  user : @signalr.UserId?,
) -> Membership {
  let state = self.disconnect(id)
  {
    ..state,
    connections: state.connections.insert(id, {
      user,
      groups: @hashset.HashSet::empty(),
    }),
    users: match user {
      Some(user) => put(state.users, user, id)
      None => state.users
    },
  }
}

///|
/// Remove a connection that ended. It leaves all its groups.
pub fn Membership::disconnect(
  self : Membership,
  id : @signalr.ConnectionId,
) -> Membership {
  guard self.connections.get(id) is Some(entry) else { return self }
  let mut groups = self.groups
  for group in entry.groups {
    groups = take(groups, group, id)
  }
  {
    connections: self.connections.remove(id),
    groups,
    users: match entry.user {
      Some(user) => take(self.users, user, id)
      None => self.users
    },
  }
}

///|
/// Add an open connection to a group. A connection that is not open is not
/// added, because it can never leave.
pub fn Membership::join(
  self : Membership,
  id : @signalr.ConnectionId,
  group : @signalr.GroupName,
) -> Membership {
  guard self.connections.get(id) is Some(entry) else { return self }
  {
    ..self,
    connections: self.connections.insert(id, {
      ..entry,
      groups: entry.groups.insert(group),
    }),
    groups: put(self.groups, group, id),
  }
}

///|
/// Remove a connection from a group. When it is not in the group, this has no
/// effect.
pub fn Membership::leave(
  self : Membership,
  id : @signalr.ConnectionId,
  group : @signalr.GroupName,
) -> Membership {
  guard self.connections.get(id) is Some(entry) else { return self }
  {
    ..self,
    connections: self.connections.insert(id, {
      ..entry,
      groups: entry.groups.remove(group),
    }),
    groups: take(self.groups, group, id),
  }
}

///|
/// The number of open connections.
pub fn Membership::connection_count(self : Membership) -> Int32 {
  self.connections.length()
}

///|
/// The number of groups. Each has one connection or more.
pub fn Membership::group_count(self : Membership) -> Int32 {
  self.groups.length()
}

///|
/// The open connections of a target, each one time.
pub fn Membership::resolve(
  self : Membership,
  target : Target,
) -> Array[@signalr.ConnectionId] {
  let all = () => self.connections.keys().collect()
  let in_group = (group : @signalr.GroupName) => {
    match self.groups.get(group) {
      Some(set) => set.iter().collect()
      None => []
    }
  }
  match target {
    All => all()
    Caller(id) => if self.connections.contains(id) { [id] } else { [] }
    Others(caller) => all().filter(id => id != caller)
    Connections(ids) =>
      distinct(ids.iter().filter(id => self.connections.contains(id)).collect())
    AllExcept(ids) => all().filter(id => !ids.contains(id))
    Groups(groups) => {
      let found = []
      for group in groups {
        found.append(in_group(group))
      }
      distinct(found)
    }
    GroupExcept(group, ids) => in_group(group).filter(id => !ids.contains(id))
    OthersInGroup(group, caller) => in_group(group).filter(id => id != caller)
    Users(users) => {
      let found = []
      for user in users {
        if self.users.get(user) is Some(set) {
          found.append(set.iter().collect())
        }
      }
      distinct(found)
    }
  }
}

///|
/// `ids` with each connection one time, in order.
fn distinct(ids : Array[@signalr.ConnectionId]) -> Array[@signalr.ConnectionId] {
  let seen : Map[@signalr.ConnectionId, Unit] = Map([])
  for id in ids {
    seen[id] = ()
  }
  seen.keys().collect()
}
