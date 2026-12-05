///|
/// Check that `body` raises the error `expected`.
fn[T, E : Error + Eq + @debug.Debug] assert_failed(
  body : () -> T raise E,
  expected : E,
) -> Unit raise {
  let found = try {
    ignore(body())
    None
  } catch {
    error => Some(error)
  }
  assert_eq(found, Some(expected))
}

///|
test "plugin and event names: each rule on both sides of its limit" {
  let valid = ["a", "Z", "heartbeat.count", "a-b_c.9", "a".repeat(128)]
  for text in valid {
    assert_eq(PluginName::parse(text).to_string(), text)
    assert_eq(EventName::parse(text).to_string(), text)
  }
  let invalid : Array[(String, NameRule)] = [
    ("", Empty),
    ("a".repeat(129), TooLong(128)),
    ("9a", FirstNotAsciiLetter),
    (".a", FirstNotAsciiLetter),
    ("é", FirstNotAsciiLetter),
    ("a b", CharNotAllowed(' ')),
    ("a/b", CharNotAllowed('/')),
    ("aé", CharNotAllowed('é')),
    ("a\u{0}", CharNotAllowed('\u{0}')),
  ]
  for (text, rule) in invalid {
    assert_failed(
      () => PluginName::parse(text),
      NameError::InvalidPluginName(text~, rule~),
    )
    assert_failed(
      () => EventName::parse(text),
      NameError::InvalidEventName(text~, rule~),
    )
  }
}

///|
test "plugin versions: each rule on both sides of its limit" {
  for text in ["1", "0.1.0-rc.1+build", "!", "~", "1".repeat(64)] {
    assert_eq(PluginVersion::parse(text).to_string(), text)
  }
  let invalid : Array[(String, NameRule)] = [
    ("", Empty),
    ("1".repeat(65), TooLong(64)),
    ("1 0", CharNotAllowed(' ')),
    ("1\u{7f}", CharNotAllowed('\u{7f}')),
  ]
  for (text, rule) in invalid {
    assert_failed(
      () => PluginVersion::parse(text),
      NameError::InvalidPluginVersion(text~, rule~),
    )
  }
}

///|
fn heartbeat_description() -> Description raise {
  Description::new(
    PluginName::parse("heartbeat"),
    PluginVersion::parse("0.1.0"),
    [EventName::parse("heartbeat.count")],
  )
}

///|
test "a description has fixed bytes, and the decoder reads them" {
  let description = heartbeat_description()
  let bytes = @utf8.encode(
    "{\"contract\":1,\"name\":\"heartbeat\",\"version\":\"0.1.0\",\"events\":[\"heartbeat.count\"]}",
  )
  assert_eq(description.encode(), bytes)
  assert_eq(Description::decode(bytes), description)
  assert_true(description.accepts(EventName::parse("heartbeat.count")))
  assert_false(description.accepts(EventName::parse("heartbeat.reset")))
  let empty = "{\"events\":[],\"more\":null,\"version\":\"1\",\"name\":\"a\",\"contract\":1}"
  assert_eq(Description::decode(@utf8.encode(empty)).events().length(), 0)
}

///|
test "a wrong description names the broken rule" {
  let count = EventName::parse("a")
  let cases : Array[(Bytes, MessageError)] = [
    (b"\xff", InvalidText(Description)),
    (b"", InvalidDescription("the text is not valid JSON")),
    (b"[]", InvalidDescription("the JSON value is not an object")),
    (b"{}", InvalidDescription("the field \"contract\" must be a whole number")),
    (
      b"{\"contract\":1.5}",
      InvalidDescription("the field \"contract\" must be a whole number"),
    ),
    (
      b"{\"contract\":2,\"name\":\"next\"}",
      UnsupportedContract(plugin=Some("next"), found=2),
    ),
    (b"{\"contract\":0}", UnsupportedContract(plugin=None, found=0)),
    (
      b"{\"contract\":1}",
      InvalidDescription("the field \"name\" must be a string"),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\"}",
      InvalidDescription("the field \"version\" must be a string"),
    ),
    (
      b"{\"contract\":1,\"name\":\"\",\"version\":\"1\",\"events\":[]}",
      InvalidName(InvalidPluginName(text="", rule=Empty)),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\",\"version\":\"\",\"events\":[]}",
      InvalidName(InvalidPluginVersion(text="", rule=Empty)),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\",\"version\":\"1\"}",
      InvalidDescription("the field \"events\" must be an array"),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\",\"version\":\"1\",\"events\":[1]}",
      InvalidDescription("each item of \"events\" must be a string"),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\",\"version\":\"1\",\"events\":[\"\"]}",
      InvalidName(InvalidEventName(text="", rule=Empty)),
    ),
    (
      b"{\"contract\":1,\"name\":\"a\",\"version\":\"1\",\"events\":[\"a\",\"b\",\"a\"]}",
      DuplicateEvent(count),
    ),
  ]
  for (bytes, error) in cases {
    assert_failed(() => Description::decode(bytes), error)
  }
}

///|
test "each request has fixed bytes, and the decoder reads them" {
  let event = EventName::parse("a.b")
  let cases : Array[(Request, Bytes)] = [
    (Describe, b""),
    (Start(b"\x00\xff"), b"\x00\xff"),
    (Handle(event, b"xy"), b"\x03\x00\x00\x00a.bxy"),
    (Handle(event, b""), b"\x03\x00\x00\x00a.b"),
    (
      Tick(Uptime::millis(0x0807060504030201)),
      b"\x01\x02\x03\x04\x05\x06\x07\x08",
    ),
    (
      Tick(Uptime::millis(0xffffffffffffffff)),
      b"\xff\xff\xff\xff\xff\xff\xff\xff",
    ),
    (Stop(Completed), b"\x00\x00\x00\x00"),
    (Stop(Requested), b"\x01\x00\x00\x00"),
    (Stop(Signal), b"\x02\x00\x00\x00"),
    (Stop(Embedder), b"\x03\x00\x00\x00"),
    (Stop(StartFailed), b"\x04\x00\x00\x00"),
    (Stop(Failed), b"\x05\x00\x00\x00"),
  ]
  for (request, bytes) in cases {
    assert_eq(request.encode(), bytes)
    assert_eq(Request::decode(request.operation(), bytes), request)
  }
}

///|
test "a wrong request names the broken rule" {
  let cases : Array[(Operation, Bytes, MessageError)] = [
    (Describe, b"x", WrongLength(expected=0, actual=1)),
    (Handle, b"\x00\x00\x00", WrongLength(expected=4, actual=3)),
    (Handle, b"\x02\x00\x00\x00a", NameBeyondEnd(2)),
    (Handle, b"\xff\xff\xff\xffa", NameBeyondEnd(0xffffffff)),
    (
      Handle,
      b"\x00\x00\x00\x00a",
      InvalidName(InvalidEventName(text="", rule=Empty)),
    ),
    (Handle, b"\x01\x00\x00\x00\xff", InvalidText(EventName)),
    (Tick, b"\x00\x00\x00\x00\x00\x00\x00", WrongLength(expected=8, actual=7)),
    (
      Tick,
      b"\x00\x00\x00\x00\x00\x00\x00\x00\x00",
      WrongLength(expected=8, actual=9),
    ),
    (Stop, b"", WrongLength(expected=4, actual=0)),
    (Stop, b"\x06\x00\x00\x00", UnknownCode(StopReason, 6)),
  ]
  for (operation, bytes, error) in cases {
    assert_failed(() => Request::decode(operation, bytes), error)
  }
}

///|
test "each reply has fixed bytes, and the decoder reads them" {
  let wake = NextStep::Wake(@lander_core.TimeLimit::millis(1000))
  let cases : Array[(Operation, Reply, Response)] = [
    (
      Start,
      Next(Idle),
      { status: Success, body: b"\x00\x00\x00\x00\x00\x00\x00\x00", },
    ),
    (
      Tick,
      Next(wake),
      { status: Success, body: b"\x01\x00\x00\x00\xe8\x03\x00\x00", },
    ),
    (
      Tick,
      Next(Wake(@lander_core.TimeLimit::millis(1))),
      { status: Success, body: b"\x01\x00\x00\x00\x01\x00\x00\x00", },
    ),
    (
      Tick,
      Next(Wake(@lander_core.TimeLimit::millis(2147483647))),
      { status: Success, body: b"\x01\x00\x00\x00\xff\xff\xff\x7f", },
    ),
    (
      Tick,
      Next(Finished),
      { status: Success, body: b"\x02\x00\x00\x00\x00\x00\x00\x00", },
    ),
    (
      Handle,
      Handled(wake, b"3"),
      { status: Success, body: b"\x01\x00\x00\x00\xe8\x03\x00\x003", },
    ),
    (
      Handle,
      Handled(Idle, b""),
      { status: Success, body: b"\x00\x00\x00\x00\x00\x00\x00\x00", },
    ),
    (
      Handle,
      Rejected("bad payload"),
      { status: Rejected, body: b"bad payload", },
    ),
    (Handle, Failed("no disk"), { status: Failure, body: b"no disk", }),
    (Stop, Stopped, { status: Success, body: b"", }),
  ]
  for (operation, reply, response) in cases {
    assert_eq(reply.encode(), response)
    assert_eq(Reply::decode(operation, response), reply)
  }
  let description = heartbeat_description()
  assert_eq(
    Reply::decode(Describe, Reply::Described(description).encode()),
    Described(description),
  )
}

///|
test "a rejection is a failure for each operation except handle" {
  for operation in ([Describe, Start, Tick, Stop] : Array[Operation]) {
    assert_eq(
      Reply::decode(operation, { status: Rejected, body: b"no", }),
      Failed("no"),
    )
  }
  // A wrong encoding of a message does not hide the message.
  assert_eq(
    Reply::decode(Tick, { status: Failure, body: b"a\xff", }),
    Failed("a\u{FFFD}"),
  )
}

///|
test "a wrong reply names the broken rule" {
  let cases : Array[(Operation, Bytes, MessageError)] = [
    (Start, b"", WrongLength(expected=8, actual=0)),
    (
      Start,
      b"\x00\x00\x00\x00\x00\x00\x00\x00x",
      WrongLength(expected=8, actual=9),
    ),
    (Handle, b"\x00\x00\x00\x00\x00\x00\x00", WrongLength(expected=8, actual=7)),
    (Tick, b"\x03\x00\x00\x00\x00\x00\x00\x00", UnknownCode(NextStep, 3)),
    (Tick, b"\x01\x00\x00\x00\x00\x00\x00\x00", InvalidWakeTime(0)),
    (Tick, b"\x01\x00\x00\x00\x00\x00\x00\x80", InvalidWakeTime(0x80000000)),
    (Tick, b"\x01\x00\x00\x00\xff\xff\xff\xff", InvalidWakeTime(0xffffffff)),
    (Tick, b"\x00\x00\x00\x00\x01\x00\x00\x00", InvalidWakeTime(1)),
    (Tick, b"\x02\x00\x00\x00\x01\x00\x00\x00", InvalidWakeTime(1)),
    (Stop, b"x", WrongLength(expected=0, actual=1)),
  ]
  for (operation, body, error) in cases {
    assert_failed(
      () => Reply::decode(operation, { status: Success, body, }),
      error,
    )
  }
}

///|
test "status codes" {
  for status in ([Success, Rejected, Failure] : Array[Status]) {
    assert_eq(Status::from_code(status.code()), status)
  }
  assert_eq(
    ([Success, Rejected, Failure] : Array[Status]).map(status => status.code()),
    [0, 1, 2],
  )
  assert_failed(
    () => Status::from_code(3),
    MessageError::UnknownCode(Status, 3),
  )
}
