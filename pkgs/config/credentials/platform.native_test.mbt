///|
/// Enable only for the dedicated native suite. Each run owns two random keys.
test "opt-in secure store round trip uses isolated synthetic entries" {
  guard @env.get_env_var("MOONLANDER_TEST_CREDENTIAL_STORE") == Some("1") else {
    return
  }
  guard @env.rand(16) is Some(nonce) else { fail("no test nonce") }
  let entry = StringBuilder()
  for byte in nonce {
    entry.write_string(byte.to_int().to_string())
    entry.write_string("-")
  }
  let key = @device.StoreKey::parse(
    application="store-test-a",
    entry=entry.to_string(),
  )
  let other = @device.StoreKey::parse(
    application="store-test-b",
    entry=entry.to_string(),
  )
  let store = @credentials.PlatformStore::{ } as &@device.CredentialStore
  assert_eq(store.contains(key), Ok(false))
  assert_eq(store.contains(other), Ok(false))
  defer ignore(store.remove(key))
  defer ignore(store.remove(other))
  assert_true(store.read(key) is Ok(None))
  let first = @device.Credential::parse("synthetic-a")
  let next = @device.Credential::parse("synthetic-b")
  assert_eq(store.save(key, first), Ok(()))
  let oversized = @device.Credential::parse("x".repeat(2561))
  assert_eq(store.save(key, oversized), Err(Failed))
  assert_true(store.read(key).unwrap().unwrap().expose() == first.expose())
  let largest = @device.Credential::parse("y".repeat(2560))
  assert_eq(store.save(key, largest), Ok(()))
  assert_true(store.read(key).unwrap().unwrap().expose() == largest.expose())
  assert_eq(store.save(other, first), Ok(()))
  assert_eq(store.contains(key), Ok(true))
  assert_eq(store.save(key, next), Ok(()))
  assert_true(store.read(key).unwrap().unwrap().expose() == next.expose())
  assert_eq(store.remove(key), Ok(()))
  assert_eq(store.remove(key), Ok(()))
  assert_eq(store.contains(key), Ok(false))
  assert_true(store.read(other).unwrap().unwrap().expose() == first.expose())
  assert_eq(store.remove(other), Ok(()))
  assert_eq(store.contains(other), Ok(false))
}
