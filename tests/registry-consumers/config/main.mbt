///|
fn main raise {
  check_device_consumer()
  let config = @library.build([
    @library.in_memory_pairs([("probe", @library.string("ready"))]),
  ])
  assert_eq(@library.get_text(config, "probe"), "ready")
  let root = @library.FileTreePath::parse("/w")
  let tree = @library.FileTree::new(complete=true)
    .with_listing(root, [
      { name: "app.json", kind: File, },
      { name: "app.toml", kind: File, },
    ])
    .with_file(
      root.child("app.json"),
      "{workspace:{}, shared:'json', profiles:{active:['metrics']}}",
    )
    .with_file(root.child("app.toml"), "shared='toml'\nretained=true")
  let conventions = @conventions.base("app")
    |> @conventions.layouts
    |> @conventions.root_policy(
      WorkspaceFirst(@library.KeyPath::parse("workspace")),
    )
    |> @conventions.member_loading(ExplicitOnly)
    |> @conventions.format_layers(
      @conventions.FormatLayers::new([
        @conventions.FormatGroup::new([@conventions.Extension::parse("json")]),
        @conventions.FormatGroup::new([@conventions.Extension::parse("toml")]),
      ]),
    )
    |> @conventions.selected_file_policy(Overlay)
    |> @conventions.profiles(@profiles.Policy::new())
  let options = @conventions.DiscoveryOptions::new(
    config=Explicit("./app.json"),
  )
  let context : @library.LoadContext = {
    tree,
    working_dir: Some(root),
    platform: Some(Linux),
    env_vars: Map([]),
    formats: [@toml.format(), @json5.format()],
  }
  guard conventions.roots(context, options~) is Done(roots) else {
    fail("complete roots requested I/O")
  }
  assert_eq(roots.workspace(), Some(root))
  let builder = @library.builder()
    |> @library.working_dir("/w")
    |> @library.format(@toml.format())
    |> @library.format(@json5.format())
    |> @conventions.add(conventions, options~)
  guard @library.load(builder, tree) is Done(layered) else {
    fail("complete load requested I/O")
  }
  assert_eq(@library.get_text(layered, "shared"), "json")
  assert_eq(@library.bind(layered, "retained"), true)
  assert_eq(layered.origins(@library.KeyPath::parse("shared"))[0].priority, 325)
  guard layered.profiles() is Resolved(resolution) else {
    fail("profiles absent")
  }
  assert_true(resolution.contains(@library.ProfileName::parse("metrics")))
  assert_eq(
    layered
    .reports()
    .filter(report => report.path == Some("/w/app.json"))
    .length(),
    1,
  )
  println("ok")
}

///|
/// A consumer can use an approved grant without writing to the host store.
fn check_device_consumer() -> Unit raise {
  let grant = @device.Grant::start(
    trusted_address="https://example.org/device",
    verification_uri="https://example.org/device",
    user_code="EXAMPLE",
    device_code="synthetic-device",
    expires_in=30,
    now_ms=0L,
  )
  let prompt = grant.prompt()
  let address : @device.VerificationAddress = prompt.address
  let user : @device.UserCode = prompt.user_code
  let expiry : @device.Instant = prompt.expires_at
  assert_eq(address.display(), "https://example.org/device")
  assert_eq(user.display(), "EXAMPLE")
  assert_eq(expiry.to_millis(), 30000L)
  let (active, ticket) = @device.State::Active(grant).poll(now_ms=5000L)
  let ticket = ticket.unwrap()
  let code : @device.DeviceCode = ticket.device_code()
  assert_true(code.expose() == "synthetic-device")
  let (done, result) = active.receive(
    ticket,
    Approved(@device.Credential::parse("synthetic-first")),
    now_ms=5100L,
  )
  assert_true(done is Ended(Completed))
  let first = result.unwrap()
  let key = @device.StoreKey::parse(application="consumer", entry="one")
  // Check the public adapter type without opening a personal keyring.
  let _platform = @credentials.PlatformStore::{ } as &@device.CredentialStore
  let managed = TemporaryStore::{ entries: {}, } as &@device.CredentialStore
  assert_eq(managed.contains(key), Ok(false))
  assert_eq(managed.save(key, first), Ok(()))
  assert_true(managed.read(key).unwrap().unwrap().expose() == first.expose())
  let next = @device.Credential::parse("synthetic-replacement")
  assert_eq(managed.save(key, next), Ok(()))
  assert_true(managed.read(key).unwrap().unwrap().expose() == next.expose())
  assert_eq(managed.remove(key), Ok(()))
  assert_true(managed.read(key) is Ok(None))
}

///|
priv struct TemporaryStore {
  entries : Map[@device.StoreKey, @device.Credential]
}

///|
impl @device.CredentialStore for TemporaryStore with fn contains(self, key) {
  Ok(self.entries.contains(key))
}

///|
impl @device.CredentialStore for TemporaryStore with fn read(self, key) {
  Ok(self.entries.get(key))
}

///|
impl @device.CredentialStore for TemporaryStore with fn save(self, key, value) {
  self.entries[key] = value
  Ok(())
}

///|
impl @device.CredentialStore for TemporaryStore with fn remove(self, key) {
  self.entries.remove(key)
  Ok(())
}
