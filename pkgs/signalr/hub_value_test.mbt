///|
test "a map with a key two times raises DuplicateKey with that key" {
  let error = try {
    ignore(@signalr.HubMap::new([("a", Null), ("b", Null), ("a", Bool(true))]))
    None
  } catch {
    err => Some(err)
  }
  assert_true(error is Some(DuplicateKey(key="a")))
  let map = @signalr.HubMap::new([("a", Null)])
  let error = try {
    ignore(map.add("a", Null))
    None
  } catch {
    err => Some(err)
  }
  assert_true(error is Some(DuplicateKey(key="a")))
}

///|
test "a map keeps the order in which its keys were added" {
  let map = @signalr.HubMap::empty()
    .add("b", Int(1L))
    .add("a", Int(2L))
    .add("c", Int(3L))
  assert_eq(map.keys(), ["b", "a", "c"])
  assert_eq(@signalr.HubMap::new([("b", Null), ("a", Null)]).keys(), ["b", "a"])
  // Maps with the same entries in another order are not equal.
  assert_true(
    @signalr.HubMap::new([("a", Null), ("b", Null)]) !=
    @signalr.HubMap::new([("b", Null), ("a", Null)]),
  )
  // `add` gives a new map and keeps the old one.
  let one = @signalr.HubMap::new([("a", Null)])
  let two = one.add("b", Null)
  assert_eq(one.length(), 1)
  assert_eq(two.length(), 2)
}

///|
test "a map gets a key exactly first, then with no regard to case" {
  let map = @signalr.HubMap::new([("UserName", Int(1L)), ("userName", Int(2L))])
  assert_eq(map.get("userName"), Some(Int(2L)))
  assert_eq(map.get("USERNAME"), None)
  assert_eq(map.get_ignore_case("USERNAME"), Some(Int(1L)))
  assert_eq(map.get_ignore_case("other"), None)
}

///|
test "a double in a payload value is finite" {
  assert_eq(@signalr.FiniteDouble::parse(1.5).value(), 1.5)
  for value in [@double.not_a_number, @double.infinity, @double.neg_infinity] {
    let failed = try {
      ignore(@signalr.FiniteDouble::parse(value))
      false
    } catch {
      NotFinite(..) => true
      _ => false
    }
    assert_true(failed)
  }
}

///|
test "the kind of each value" {
  let kinds = [
    @signalr.HubValue::Null,
    Bool(true),
    Int(1L),
    UInt(1UL),
    Double(@signalr.FiniteDouble::parse(1.0)),
    String("a"),
    Bytes(b"\x01"),
    Timestamp(@signalr.Timestamp::from_unix(0L)),
    @signalr.HubValue::array([]),
    Map(@signalr.HubMap::empty()),
  ].map(value => value.kind().label())
  assert_eq(kinds, [
    "null", "a boolean", "an integer", "an integer", "a number", "a string", "bytes",
    "a timestamp", "an array", "an object",
  ])
}
