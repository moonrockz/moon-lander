///|
test "portable hosts never claim a persistent store" {
  let store = @credentials.PlatformStore::{ } as &@device.CredentialStore
  let key = @device.StoreKey::parse(application="example", entry="a")
  assert_eq(store.contains(key), Err(Unavailable))
  assert_true(store.read(key) is Err(Unavailable))
  assert_eq(
    store.save(key, @device.Credential::parse("sample")),
    Err(Unavailable),
  )
  assert_eq(store.remove(key), Err(Unavailable))
}
