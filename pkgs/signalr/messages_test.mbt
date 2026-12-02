///|
fn protocol_error(text : String) -> @signalr.ProtocolError? {
  try {
    ignore(@signalr.HubMessage::parse(text))
    None
  } catch {
    err => Some(err)
  }
}

///|
test "two messages in one frame" {
  let (buffer, messages) = @signalr.FrameBuffer::empty().push(
    "{\"type\":6}\u{1E}{\"type\":6}\u{1E}",
  )
  assert_eq(messages, ["{\"type\":6}", "{\"type\":6}"])
  assert_eq(buffer.pending_length(), 0)
  let parsed = messages.map(text => @signalr.HubMessage::parse(text))
  assert_eq(parsed, [Ping, Ping])
}

///|
test "a message split over two frames" {
  let (buffer, first) = @signalr.FrameBuffer::empty().push("{\"type\":")
  assert_eq(first, [])
  let (buffer, second) = buffer.push("6}\u{1E}")
  assert_eq(second, ["{\"type\":6}"])
  assert_eq(buffer, @signalr.FrameBuffer::empty())
  // Text after a separator stays until its separator arrives.
  let (rest, items) = @signalr.FrameBuffer::empty().push(
    "{\"type\":6}\u{1E}{\"ty",
  )
  assert_eq(items, ["{\"type\":6}"])
  assert_eq(rest.pending_length(), 4)
  // A character outside the BMP does not move the cut.
  let (_, wide) = @signalr.FrameBuffer::empty().push("\"😀\"\u{1E}x\u{1E}")
  assert_eq(wide, ["\"😀\"", "x"])
}

///|
test "written messages end with the separator" {
  let ping : @signalr.HubMessage = Ping
  assert_eq(ping.to_frame(), "{\"type\":6}\u{1E}")
  assert_eq(ping.to_json_text(), "{\"type\":6}")
}

///|
test "read an Invocation" {
  let message = @signalr.HubMessage::parse(
    "{\"type\":1,\"invocationId\":\"7\",\"target\":\"send\",\"arguments\":[\"hi\"],\"streamIds\":[\"s1\"]}",
  )
  guard message is Invocation(invocation) else {
    fail("expected an Invocation")
  }
  assert_eq(invocation.invocation_id, Some(@signalr.InvocationId::parse("7")))
  assert_eq(invocation.target, @signalr.MethodName::parse("send"))
  assert_eq(invocation.arguments.length(), 1)
  assert_eq(invocation.arguments[0], String("hi"))
  assert_eq(invocation.stream_ids.length(), 1)
  assert_eq(invocation.stream_ids[0], @signalr.StreamId::parse("s1"))
}

///|
test "read a Close with a reconnect hint" {
  let message = @signalr.HubMessage::parse(
    "{\"type\":7,\"error\":\"restart\",\"allowReconnect\":true}",
  )
  guard message is Close(close) else { fail("expected a Close") }
  assert_eq(close.error, Some("restart"))
  assert_true(close.allow_reconnect)
  guard @signalr.HubMessage::parse("{\"type\":7}") is Close(plain) else {
    fail("expected a Close")
  }
  assert_eq(plain.error, None)
  assert_false(plain.allow_reconnect)
}

///|
test "the type of stateful reconnect is not supported" {
  assert_true(
    protocol_error("{\"type\":8,\"sequenceId\":1}")
    is Some(UnsupportedMessageType(message_type=8)),
  )
  assert_true(
    protocol_error("{\"type\":0}")
    is Some(UnsupportedMessageType(message_type=0)),
  )
  assert_true(
    protocol_error("{\"type\":9}")
    is Some(UnsupportedMessageType(message_type=9)),
  )
  let message = match protocol_error("{\"type\":8}") {
    Some(err) => err.message()
    None => ""
  }
  assert_eq(message, "The message type 8 is not supported.")
}

///|
test "strict message fields" {
  assert_true(
    protocol_error("{\"type\":1,\"arguments\":[]}")
    is Some(MissingField(field="target")),
  )
  assert_true(
    protocol_error("{\"type\":6,\"extra\":1}")
    is Some(UnknownField(field="extra")),
  )
  assert_true(
    protocol_error("{\"type\":1,\"target\":3,\"arguments\":[]}")
    is Some(WrongFieldType(field="target", ..)),
  )
  assert_true(
    protocol_error("{\"type\":1,\"target\":\"a\",\"arguments\":{}}")
    is Some(WrongFieldType(field="arguments", ..)),
  )
  assert_true(
    protocol_error("{\"target\":\"a\"}") is Some(MissingField(field="type")),
  )
  assert_true(
    protocol_error("{\"type\":\"1\"}") is Some(WrongFieldType(field="type", ..)),
  )
  assert_true(protocol_error("[1]") is Some(NotAnObject))
  assert_true(protocol_error("{\"type\":") is Some(InvalidJson(..)))
  assert_true(
    protocol_error("{\"type\":6,\"type\":6}") is Some(InvalidJson(..)),
  )
  assert_true(
    protocol_error("{\"type\":2,\"item\":1}")
    is Some(MissingField(field="invocationId")),
  )
  assert_true(
    protocol_error("{\"type\":2,\"invocationId\":\"1\"}")
    is Some(MissingField(field="item")),
  )
  // Ping takes no headers.
  assert_true(
    protocol_error("{\"type\":6,\"headers\":{}}")
    is Some(UnknownField(field="headers")),
  )
  assert_true(
    protocol_error(
      "{\"type\":1,\"target\":\"a\",\"arguments\":[],\"headers\":{\"a\":1}}",
    )
    is Some(WrongFieldType(field="headers", ..)),
  )
}

///|
test "headers are kept" {
  let message = @signalr.HubMessage::parse(
    "{\"type\":1,\"target\":\"send\",\"arguments\":[],\"headers\":{\"trace\":\"abc\"}}",
  )
  guard message is Invocation(invocation) else {
    fail("expected an Invocation")
  }
  assert_eq(invocation.headers.get("trace"), Some("abc"))
  assert_eq(invocation.invocation_id, None)
  assert_eq(
    message.to_json_text(),
    "{\"type\":1,\"target\":\"send\",\"arguments\":[],\"headers\":{\"trace\":\"abc\"}}",
  )
  for
    text in [
      "{\"type\":2,\"invocationId\":\"1\",\"item\":1,\"headers\":{\"a\":\"b\"}}",
      "{\"type\":3,\"invocationId\":\"1\",\"headers\":{\"a\":\"b\"}}", "{\"type\":4,\"invocationId\":\"1\",\"target\":\"t\",\"arguments\":[],\"headers\":{\"a\":\"b\"}}",
      "{\"type\":5,\"invocationId\":\"1\",\"headers\":{\"a\":\"b\"}}", "{\"type\":7,\"headers\":{\"a\":\"b\"}}",
    ] {
    assert_eq(@signalr.HubMessage::parse(text).to_json_text(), text)
  }
}

///|
test "a completion holds a result, an error or neither" {
  assert_true(
    protocol_error(
      "{\"type\":3,\"invocationId\":\"1\",\"result\":1,\"error\":\"x\"}",
    )
    is Some(ResultAndError(..)),
  )
  guard @signalr.HubMessage::parse("{\"type\":3,\"invocationId\":\"1\"}")
    is Completion(empty) else {
    fail("expected a Completion")
  }
  assert_eq(empty.outcome, NoResult)
  guard @signalr.HubMessage::parse(
      "{\"type\":3,\"invocationId\":\"1\",\"result\":null}",
    )
    is Completion(null_result) else {
    fail("expected a Completion")
  }
  assert_eq(null_result.outcome, Result(Null))
  guard @signalr.HubMessage::parse(
      "{\"type\":3,\"invocationId\":\"1\",\"error\":\"boom\"}",
    )
    is Completion(failed) else {
    fail("expected a Completion")
  }
  assert_eq(failed.outcome, Error("boom"))
}

///|
test "an invocation ID has at most 128 characters" {
  let long = "a".repeat(128)
  let ok = @signalr.HubMessage::parse(
    "{\"type\":5,\"invocationId\":\"\{long}\"}",
  )
  assert_true(ok is CancelInvocation(_))
  let error = protocol_error(
    "{\"type\":5,\"invocationId\":\"\{"a".repeat(129)}\"}",
  )
  guard error
    is Some(BadIdentifier(field~, error=InvalidIdentifier(rule~, ..)) as err) else {
    fail("expected BadIdentifier")
  }
  assert_eq(field, "invocationId")
  assert_true(rule is TooLong(limit=128, length=129))
  assert_true(err.message().contains("the limit is 128"))
}

///|
test "messages round trip through their JSON text" {
  let messages : Array[@signalr.HubMessage] = [
    Invocation({
      invocation_id: Some(@signalr.InvocationId::parse("1")),
      target: @signalr.MethodName::parse("add"),
      arguments: ReadOnlyArray::from_array([Int(1L), Int(2L)]),
      stream_ids: ReadOnlyArray::from_array([@signalr.StreamId::parse("2")]),
      headers: @signalr.Headers::empty(),
    }),
    StreamItem({
      invocation_id: @signalr.InvocationId::parse("1"),
      item: @signalr.HubValue::Map(
        @signalr.HubMap::new([("b", Int(1L)), ("a", Null)]),
      ),
      headers: @signalr.Headers::empty(),
    }),
    Completion({
      invocation_id: @signalr.InvocationId::parse("1"),
      outcome: Result(Int(3L)),
      headers: @signalr.Headers::empty(),
    }),
    StreamInvocation({
      invocation_id: @signalr.InvocationId::parse("2"),
      target: @signalr.MethodName::parse("counter"),
      arguments: ReadOnlyArray::from_array([]),
      stream_ids: ReadOnlyArray::from_array([]),
      headers: @signalr.Headers::empty(),
    }),
    CancelInvocation({
      invocation_id: @signalr.InvocationId::parse("2"),
      headers: @signalr.Headers::empty(),
    }),
    Ping,
    Close({
      error: Some("bye"),
      allow_reconnect: true,
      headers: @signalr.Headers::empty(),
    }),
  ]
  for message in messages {
    assert_eq(@signalr.HubMessage::parse(message.to_json_text()), message)
  }
  assert_eq(
    messages[0].to_json_text(),
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"add\",\"arguments\":[1,2],\"streamIds\":[\"2\"]}",
  )
  assert_eq(
    messages[1].to_json_text(),
    "{\"type\":2,\"invocationId\":\"1\",\"item\":{\"b\":1,\"a\":null}}",
  )
}

///|
test "payload numbers keep their exact integers" {
  let read = (text : String) => @signalr.HubValue::parse_json(text)
  assert_eq(read("9007199254740993"), Int(9007199254740993L))
  assert_eq(read("-9223372036854775808"), Int(-9223372036854775807L - 1L))
  assert_eq(read("18446744073709551615"), UInt(18446744073709551615UL))
  assert_eq(read("1.5"), Double(@signalr.FiniteDouble::parse(1.5)))
  assert_eq(read("1e2"), Int(100L))
  assert_eq(read("1.8446744073709551615e19"), UInt(18446744073709551615UL))
  assert_eq(read("-0"), Int(0L))
  assert_true(
    try {
      ignore(read("1e400"))
      false
    } catch {
      NumberOutOfRange(..) => true
      _ => false
    },
  )
  assert_eq(
    @signalr.HubValue::Int(9007199254740993L).to_json_text(),
    "9007199254740993",
  )
  assert_eq(
    @signalr.HubValue::UInt(18446744073709551615UL).to_json_text(),
    "18446744073709551615",
  )
  assert_eq(
    @signalr.HubValue::Double(@signalr.FiniteDouble::parse(0.5)).to_json_text(),
    "0.5",
  )
  assert_eq(@signalr.HubValue::Bytes(b"\x01\x02").to_json_text(), "\"AQI=\"")
  assert_eq(
    @signalr.HubValue::Timestamp(
      @signalr.Timestamp::parse("2026-12-01T10:15:00Z"),
    ).to_json_text(),
    "\"2026-12-01T10:15:00Z\"",
  )
  // A big integer reads into the int codec exactly, and 1e2 reads as 100.
  assert_eq(@signalr.int().decode(read("1e2")), 100)
}

///|
test "one frame with many messages, and one message in many frames" {
  let ping = "{\"type\":6}\u{1E}"
  let (rest, messages) = @signalr.FrameBuffer::empty().push(ping.repeat(5000))
  assert_eq(messages.length(), 5000)
  assert_eq(rest, @signalr.FrameBuffer::empty())
  let mut buffer = @signalr.FrameBuffer::empty()
  for char in "{\"é\":\"😀\"}" {
    let (next, messages) = buffer.push(char.to_string())
    buffer = next
    assert_eq(messages, [])
  }
  assert_eq(buffer.pending_length(), 10)
  assert_eq(buffer.pending_utf8_length(), 13)
  let (whole, _) = @signalr.FrameBuffer::empty().push("{\"é\":\"😀\"}")
  assert_eq(buffer, whole)
  let (_, messages) = buffer.push("\u{1E}")
  assert_eq(messages, ["{\"é\":\"😀\"}"])
}
