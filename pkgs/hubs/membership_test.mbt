///|
fn connection(text : String) -> @signalr.ConnectionId {
  @signalr.ConnectionId::parse(text) catch {
    _ => panic()
  }
}

///|
fn group(text : String) -> @signalr.GroupName {
  @signalr.GroupName::parse(text) catch {
    _ => panic()
  }
}

///|
fn user(text : String) -> @signalr.UserId {
  @signalr.UserId::parse(text) catch {
    _ => panic()
  }
}

///|
/// The connections of `target` as sorted texts.
fn reached(state : @hubs.Membership, target : @hubs.Target) -> Array[String] {
  let ids = state.resolve(target).map(id => id.to_string())
  ids.sort()
  ids
}

///|
/// A, B and C are open. A and B are in `room1`, B and C in `room2`. A and C
/// belong to the user `ana`.
fn three() -> @hubs.Membership {
  @hubs.Membership::empty()
  .connect(connection("A"), Some(user("ana")))
  .connect(connection("B"), None)
  .connect(connection("C"), Some(user("ana")))
  .join(connection("A"), group("room1"))
  .join(connection("B"), group("room1"))
  .join(connection("B"), group("room2"))
  .join(connection("C"), group("room2"))
}

///|
test "each target gives its connections one time" {
  let state = three()
  let ids = (texts : Array[String]) => {
    ReadOnlyArray::from_array(texts.map(connection))
  }
  let groups = (texts : Array[String]) => {
    ReadOnlyArray::from_array(texts.map(group))
  }
  let cases : Array[(@hubs.Target, Array[String])] = [
    (All, ["A", "B", "C"]),
    (Caller(connection("A")), ["A"]),
    (Others(connection("A")), ["B", "C"]),
    (Connections(ids(["B", "B", "X"])), ["B"]),
    (AllExcept(ids(["A", "B"])), ["C"]),
    (Groups(groups(["room1"])), ["A", "B"]),
    (Groups(groups(["room1", "room2"])), ["A", "B", "C"]),
    (Groups(groups(["none"])), []),
    (GroupExcept(group("room1"), ids(["B"])), ["A"]),
    (OthersInGroup(group("room1"), connection("A")), ["B"]),
    (Users(ReadOnlyArray::from_array([user("ana")])), ["A", "C"]),
    (Users(ReadOnlyArray::from_array([user("bob")])), []),
  ]
  for case in cases {
    assert_eq(reached(state, case.0), case.1)
  }
}

///|
test "a connection leaves its groups and its user when it disconnects" {
  let state = three().disconnect(connection("A"))
  assert_eq(
    reached(state, Groups(ReadOnlyArray::from_array([group("room1")]))),
    ["B"],
  )
  assert_eq(reached(state, Users(ReadOnlyArray::from_array([user("ana")]))), [
    "C",
  ])
  assert_eq(reached(state, Caller(connection("A"))), [])
  assert_eq(state.connection_count(), 2)
  // A connection that ended cannot join a group again.
  let late = state.join(connection("A"), group("room1"))
  assert_eq(
    reached(late, Groups(ReadOnlyArray::from_array([group("room1")]))),
    ["B"],
  )
  // A second disconnect has no effect.
  assert_eq(state.disconnect(connection("A")).connection_count(), 2)
}

///|
test "a group exists while it has a connection" {
  let state = three()
  assert_eq(state.group_count(), 2)
  // A is not in room2, so the removal has no effect.
  let same = state.leave(connection("A"), group("room2"))
  assert_eq(
    reached(same, Groups(ReadOnlyArray::from_array([group("room2")]))),
    ["B", "C"],
  )
  let fewer = state
    .leave(connection("B"), group("room2"))
    .leave(connection("C"), group("room2"))
  assert_eq(fewer.group_count(), 1)
}
