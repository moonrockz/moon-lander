///|
priv struct Fixture {
  entries : Map[@device.StoreKey, @device.Credential]
  mut locked : Bool
  mut full : Bool
}

///|
impl @device.CredentialStore for Fixture with fn contains(self, key) {
  if self.locked {
    Err(Unavailable)
  } else {
    Ok(self.entries.contains(key))
  }
}

///|
impl @device.CredentialStore for Fixture with fn read(self, key) {
  if self.locked {
    Err(Unavailable)
  } else {
    Ok(self.entries.get(key))
  }
}

///|
impl @device.CredentialStore for Fixture with fn save(self, key, value) {
  if self.locked {
    return Err(Unavailable)
  }
  if self.full {
    return Err(Failed)
  }
  self.entries[key] = value
  Ok(())
}

///|
impl @device.CredentialStore for Fixture with fn remove(self, key) {
  if self.locked {
    return Err(Unavailable)
  }
  self.entries.remove(key)
  Ok(())
}

///|
test "an explicit save affects only the selected application and generation" {
  let fixture : Fixture = { entries: {}, locked: false, full: false, }
  let store = fixture as &@device.CredentialStore
  let key = @device.StoreKey::parse(application="one", entry="x")
  let other = @device.StoreKey::parse(application="two", entry="x")
  let first = @device.Credential::parse("synthetic-a")
  let replacement = @device.Credential::parse("synthetic-b")
  assert_eq(store.contains(key), Ok(false))
  assert_eq(fixture.entries.length(), 0)
  assert_eq(store.save(key, first), Ok(()))
  assert_eq(store.save(other, first), Ok(()))
  assert_eq(store.contains(key), Ok(true))
  fixture.full = true
  assert_eq(store.save(key, replacement), Err(Failed))
  assert_eq(store.read(key).unwrap().unwrap().expose(), "synthetic-a")
  fixture.full = false
  assert_eq(store.save(key, replacement), Ok(()))
  assert_eq(store.read(key).unwrap().unwrap().expose(), "synthetic-b")
  fixture.locked = true
  assert_eq(store.contains(key), Err(Unavailable))
  assert_true(store.read(key) is Err(Unavailable))
  assert_eq(store.remove(key), Err(Unavailable))
  fixture.locked = false
  assert_eq(store.remove(key), Ok(()))
  assert_eq(store.remove(key), Ok(()))
  assert_true(store.read(key) is Ok(None))
  assert_eq(store.read(other).unwrap().unwrap().expose(), "synthetic-a")
}

///|
test "scoped keys have one canonical spelling" {
  for part in ["", "a.b", "A", "one/two", "é", "a".repeat(97)] {
    assert_true(
      (Some(@device.StoreKey::parse(application=part, entry="a")) catch {
        _ => None
      })
      is None,
    )
    assert_true(
      (Some(@device.StoreKey::parse(application="a", entry=part)) catch {
        _ => None
      })
      is None,
    )
  }
  for size in [1, 95, 96] {
    let part = "a".repeat(size)
    assert_eq(
      @device.StoreKey::parse(application=part, entry="1-_").name(),
      "moon-lander.device." + part + ".1-_",
    )
  }
}
