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

///|
test "the frame constants of the ABI are the constants of the frame codec" {
  assert_eq(FRAME_HEADER_SIZE, @plugins.FRAME_HEADER_LENGTH)
  assert_eq(FRAME_VERSION, @plugins.FRAME_VERSION)
  let frames : Array[(@plugins.Frame, UInt32)] = [
    (Call(Describe, b""), FRAME_KIND_CALL),
    (Reply(Success, b""), FRAME_KIND_REPLY),
    (Log(Trace, ""), FRAME_KIND_LOG),
    (Wake, FRAME_KIND_WAKE),
  ]
  for item in frames {
    let (frame, kind) = item
    let bytes = frame.encode()
    let mark = bytes[0].to_uint() |
      (bytes[1].to_uint() << 8) |
      (bytes[2].to_uint() << 16) |
      (bytes[3].to_uint() << 24)
    assert_eq(mark, FRAME_MARK)
    assert_eq(bytes[6].to_uint() | (bytes[7].to_uint() << 8), kind)
  }
}
