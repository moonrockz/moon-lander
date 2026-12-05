///|
test "each table function has the name of its field in the header" {
  let names = [
    TableFunction::Create,
    Describe,
    Start,
    Handle,
    Tick,
    Stop,
    Destroy,
  ].map(function => function.name())
  assert_eq(names, [
    "create", "describe", "start", "handle", "tick", "stop", "destroy",
  ])
}

///|
test "each load error names its values" {
  let errors : Array[NativePluginError] = [
    NullTable,
    UnsupportedVersion(found=2, supported=1),
    TableTooSmall(size=32, minimum=64),
    MissingFunction(Handle),
    CreateFailed(status=7),
    NoMemory,
  ]
  assert_eq(errors.map(error => error.message()), [
    "the entry function of the plugin gave no service table", "the service table has ABI version 2, and the host supports version 1",
    "the service table has 32 bytes, and version 1 needs at least 64", "the service table has no function handle",
    "the plugin did not create an instance: status 7", "the host had no memory for an instance of the plugin",
  ])
}
