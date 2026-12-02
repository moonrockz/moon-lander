///|
/// A user name for the tests: 1 to 32 characters.
#derive(Eq, Debug)
struct UserName {
  text : String
}

///|
#derive(Eq, Debug)
suberror UserNameError {
  EmptyUserName
}

///|
fn UserName::parse(text : String) -> UserName raise UserNameError {
  guard !text.is_empty() else { raise EmptyUserName }
  { text, }
}

///|
fn UserName::to_text(self : UserName) -> String {
  self.text
}

///|
let user_name : @signalr.Codec[UserName] = @signalr.string().parse(
  UserName::parse,
  UserName::to_text,
)

///|
#derive(Eq, Debug)
enum Priority {
  Low
  Normal
  High
}

///|
impl Show for Priority with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
#derive(Eq, Debug)
struct ChatMessage {
  user_name : UserName
  text : String
  sent_at : @signalr.Timestamp
  priority : Priority
}

///|
let chat_message : @signalr.Codec[ChatMessage] = @signalr.record4(
  (user_name, text, sent_at, priority) => {
    user_name,
    text,
    sent_at,
    priority,
  },
  @signalr.field("user_name", user_name, m => m.user_name),
  @signalr.field("text", @signalr.string(), m => m.text),
  @signalr.field("sent_at", @signalr.timestamp(), m => m.sent_at),
  @signalr.field("priority", @signalr.enumeration([Low, Normal, High]), m => {
    m.priority
  }),
)

///|
fn codec_error(
  f : () -> Unit raise @signalr.CodecError,
) -> @signalr.CodecError? {
  try {
    f()
    None
  } catch {
    err => Some(err)
  }
}

///|
test "a record codec round trip gives an equal record" {
  let message = {
    user_name: UserName::parse("ana"),
    text: "hi",
    sent_at: @signalr.Timestamp::parse("2026-12-01T10:15:00Z"),
    priority: High,
  }
  let value = chat_message.encode(message)
  assert_eq(chat_message.decode(value), message)
  guard value is @signalr.HubValue::Map(map) else { fail("expected an object") }
  assert_eq(map.keys(), ["userName", "text", "sentAt", "priority"])
  assert_eq(map.get("priority"), Some(Int(2L)))
}

///|
test "a tuple codec round trip of two arguments" {
  let args = @signalr.tuple2(@signalr.string(), @signalr.int())
  let value = args.encode(("ana", 3))
  assert_eq(value, @signalr.HubValue::array([String("ana"), Int(3L)]))
  assert_eq(args.decode(value), ("ana", 3))
  let three = @signalr.tuple3(
    @signalr.bool(),
    @signalr.double(),
    @signalr.unit(),
  )
  assert_eq(three.decode(three.encode((true, 1.5, ()))), (true, 1.5, ()))
  let four = @signalr.tuple4(
    @signalr.string(),
    @signalr.int64(),
    @signalr.option(@signalr.int()),
    @signalr.array(@signalr.bool()),
  )
  let value = ("a", -5L, None, [true, false])
  assert_eq(four.decode(four.encode(value)), value)
}

///|
test "decoding runs the smart constructor and keeps the path and its error" {
  let args = @signalr.tuple2(user_name, @signalr.string())
  let path = @signalr.Path::named("arguments")
  let error = codec_error(() => {
    ignore(
      args.decode(@signalr.HubValue::array([String(""), String("hi")]), path~),
    )
  })
  guard error is Some(Rejected(path=failed, cause~) as err) else {
    fail("expected Rejected")
  }
  assert_eq(failed.to_string(), "arguments[0]")
  assert_true(cause is EmptyUserName)
  assert_true(err.message().has_prefix("arguments[0]: "))
  let (name, _) = args.decode(
    @signalr.HubValue::array([String("ana"), String("hi")]),
    path~,
  )
  assert_eq(name, UserName::parse("ana"))
}

///|
test "a wrong number of arguments gives both numbers" {
  let args = @signalr.tuple2(@signalr.string(), @signalr.string())
  let error = codec_error(() => {
    ignore(
      args.decode(
        @signalr.HubValue::array([String("ana")]),
        path=@signalr.Path::named("arguments"),
      ),
    )
  })
  guard error is Some(LengthMismatch(path~, expected~, found~) as err) else {
    fail("expected LengthMismatch")
  }
  assert_eq(path.to_string(), "arguments")
  assert_eq((expected, found), (2, 1))
  assert_eq(err.message(), "arguments: expected 2 items, found 1")
}

///|
test "decode errors give the path of nested values" {
  let codec = @signalr.array(chat_message)
  let value = @signalr.HubValue::array([
    @signalr.HubValue::Map(
      @signalr.HubMap::new([
        ("userName", String("ana")),
        ("text", Int(1L)),
        ("sentAt", String("2026-12-01T10:15:00Z")),
        ("priority", Int(0L)),
      ]),
    ),
  ])
  let error = codec_error(() => ignore(codec.decode(value)))
  guard error is Some(TypeMismatch(path~, expected~, found~)) else {
    fail("expected TypeMismatch")
  }
  assert_eq(path.to_string(), "$[0].text")
  assert_eq(expected, String)
  assert_eq(found, Integer)
  let missing = @signalr.HubValue::Map(
    @signalr.HubMap::new([("userName", String("ana"))]),
  )
  let error = codec_error(() => ignore(chat_message.decode(missing)))
  guard error is Some(MissingProperty(path~, name~)) else {
    fail("expected MissingProperty")
  }
  assert_eq((path.to_string(), name), ("$", "text"))
}

///|
test "the default property names are camelCase" {
  assert_eq(@signalr.camel_case("user_name"), "userName")
  assert_eq(@signalr.camel_case("sent_at"), "sentAt")
  assert_eq(@signalr.camel_case("text"), "text")
  assert_eq(@signalr.camel_case("UserName"), "userName")
  assert_eq(@signalr.camel_case("a_b_c"), "aBC")
  assert_eq(@signalr.camel_case("URL_value"), "urlValue")
  // The results of JsonNamingPolicy.CamelCase of .NET 11 for the same names.
  for
    case in [
      ("userName", "userName"),
      ("URLValue", "urlValue"),
      ("URL", "url"),
      ("ID", "id"),
      ("IDs", "iDs"),
      ("XMLHttpRequest", "xmlHttpRequest"),
      ("IPAddress", "ipAddress"),
      ("A", "a"),
      ("AB", "ab"),
      ("ABc", "aBc"),
      ("ABC", "abc"),
      ("aBC", "aBC"),
      ("A1", "a1"),
      ("A1B", "a1B"),
      ("URL2Go", "urL2Go"),
      ("UserID", "userID"),
    ] {
    assert_eq(@signalr.camel_case(case.0), case.1)
  }
  let field : @signalr.Field[ChatMessage, String] = @signalr.field(
    "user_name",
    @signalr.string(),
    m => m.text,
  )
  assert_eq(field.property(), "userName")
  let explicit : @signalr.Field[ChatMessage, String] = @signalr.field(
    "user_name",
    @signalr.string(),
    m => m.text,
    property="user",
  )
  assert_eq(explicit.property(), "user")
}

///|
test "decode reads property names with no regard to case and ignores others" {
  let value = @signalr.HubValue::Map(
    @signalr.HubMap::new([
      ("USERNAME", String("ana")),
      ("Text", String("hi")),
      ("sentat", String("2026-12-01T10:15:00Z")),
      ("priority", Int(1L)),
      ("extra", Bool(true)),
    ]),
  )
  let message = chat_message.decode(value)
  assert_eq(message.user_name, UserName::parse("ana"))
  assert_eq(message.priority, Normal)
}

///|
test "a missing optional property decodes to None" {
  let codec = @signalr.record2(
    (a, b) => (a, b),
    @signalr.field("name", @signalr.string(), r => r.0),
    @signalr.field("nick_name", @signalr.option(@signalr.string()), r => r.1),
  )
  assert_eq(
    codec.decode(
      @signalr.HubValue::Map(@signalr.HubMap::new([("name", String("a"))])),
    ),
    ("a", None),
  )
  assert_eq(codec.decode(codec.encode(("a", Some("b")))), ("a", Some("b")))
  assert_eq(
    codec.encode(("a", None)),
    @signalr.HubValue::Map(
      @signalr.HubMap::new([("name", String("a")), ("nickName", Null)]),
    ),
  )
}

///|
test "enums are numbers by default and names by an explicit choice" {
  let numbers = @signalr.enumeration([Low, Normal, High])
  assert_eq(numbers.encode(Normal), Int(1L))
  assert_eq(numbers.decode(Int(2L)), High)
  assert_true(
    codec_error(() => ignore(numbers.decode(Int(3L))))
    is Some(UnknownEnumValue(..)),
  )
  let explicit = @signalr.enum_numbers(
    @signalr.EnumMapping::new([(Low, 10), (High, 20)]),
  )
  assert_eq(explicit.encode(High), Int(20L))
  assert_eq(explicit.decode(Int(10L)), Low)
  assert_true(
    codec_error(() => ignore(explicit.encode(Normal)))
    is Some(UnknownEnumValue(..)),
  )
  let names = @signalr.enum_names(
    @signalr.EnumMapping::new([(Low, "Low"), (Normal, "Normal"), (High, "High")]),
  )
  assert_eq(names.encode(High), String("High"))
  assert_eq(names.decode(String("Normal")), Normal)
  assert_eq(names.decode(String("high")), High)
  assert_true(
    codec_error(() => ignore(names.decode(String("Top"))))
    is Some(UnknownEnumValue(..)),
  )
  assert_true(
    codec_error(() => ignore(names.decode(Int(1L))))
    is Some(TypeMismatch(expected=String, ..)),
  )
}

///|
test "bytes are Bytes in the tree and Base64 text in JSON" {
  let codec = @signalr.bytes()
  assert_eq(codec.encode(b"\x01\x02"), Bytes(b"\x01\x02"))
  assert_eq(codec.decode(String("AQI=")), b"\x01\x02")
  assert_eq(codec.decode(Bytes(b"\x01\x02")), b"\x01\x02")
  assert_eq(@base64.encode(b"\x01\x02"), "AQI=")
  assert_true(
    codec_error(() => ignore(codec.decode(String("A!I="))))
    is Some(InvalidText(format=Base64, ..)),
  )
}

///|
test "timestamps decode from a timestamp or ISO 8601 text" {
  let codec = @signalr.timestamp()
  let instant = @signalr.Timestamp::parse("2026-12-01T10:15:00Z")
  assert_eq(codec.encode(instant), Timestamp(instant))
  assert_eq(codec.decode(String("2026-12-01T11:15:00+01:00")), instant)
  assert_true(
    codec_error(() => ignore(codec.decode(String("yesterday"))))
    is Some(InvalidText(format=Timestamp, ..)),
  )
}

///|
test "the default 64-bit integer codec uses the JavaScript safe range" {
  let codec = @signalr.int64()
  assert_eq(codec.encode(9007199254740991L), Int(9007199254740991L))
  assert_eq(codec.encode(-9007199254740991L), Int(-9007199254740991L))
  let error = codec_error(() => ignore(codec.encode(9007199254740992L)))
  guard error is Some(IntegerOutOfRange(value~, min~, max~, ..) as err) else {
    fail("expected IntegerOutOfRange")
  }
  assert_eq(
    (value, min, max),
    ("9007199254740992", "-9007199254740991", "9007199254740991"),
  )
  assert_true(err.message().contains("-9007199254740991 to 9007199254740991"))
  assert_true(
    codec_error(() => ignore(codec.encode(-9007199254740992L)))
    is Some(IntegerOutOfRange(..)),
  )
  assert_eq(codec.decode(Int(9007199254740991L)), 9007199254740991L)
  assert_true(
    codec_error(() => ignore(codec.decode(Int(9007199254740992L))))
    is Some(IntegerOutOfRange(..)),
  )
  assert_true(
    codec_error(() => ignore(codec.decode(UInt(18446744073709551615UL))))
    is Some(IntegerOutOfRange(..)),
  )
  let unsigned = @signalr.uint64()
  assert_eq(unsigned.encode(9007199254740991UL), UInt(9007199254740991UL))
  assert_true(
    codec_error(() => ignore(unsigned.encode(9007199254740992UL)))
    is Some(IntegerOutOfRange(..)),
  )
  assert_true(
    codec_error(() => ignore(unsigned.decode(Int(-1L))))
    is Some(IntegerOutOfRange(..)),
  )
}

///|
test "64-bit integers as text are an explicit choice for the full range" {
  let codec = @signalr.int64_as_text()
  assert_eq(codec.encode(9007199254740992L), String("9007199254740992"))
  assert_eq(codec.decode(String("9007199254740992")), 9007199254740992L)
  assert_eq(
    codec.decode(String("-9223372036854775808")),
    -9223372036854775807L - 1L,
  )
  assert_eq(codec.decode(String("9223372036854775807")), 9223372036854775807L)
  assert_eq(codec.decode(Int(5L)), 5L)
  assert_eq(codec.decode(String("-0")), 0L)
  assert_true(
    codec_error(() => ignore(codec.decode(String("9223372036854775808"))))
    is Some(IntegerOutOfRange(..)),
  )
  for text in ["", "-", "+1", "1.0", "1e2", " 1", "0x10"] {
    assert_true(
      codec_error(() => ignore(codec.decode(String(text))))
      is Some(InvalidText(format=Integer, ..)),
    )
  }
  let unsigned = @signalr.uint64_as_text()
  assert_eq(
    unsigned.encode(18446744073709551615UL),
    String("18446744073709551615"),
  )
  assert_eq(
    unsigned.decode(String("18446744073709551615")),
    18446744073709551615UL,
  )
  assert_true(
    codec_error(() => ignore(unsigned.decode(String("18446744073709551616"))))
    is Some(IntegerOutOfRange(..)),
  )
}

///|
test "integer decoding is strict and does not round" {
  let codec = @signalr.int()
  let half = @signalr.HubValue::Double(@signalr.FiniteDouble::parse(1.5))
  let error = codec_error(() => ignore(codec.decode(half)))
  guard error is Some(NotAnInteger(value~, ..) as err) else {
    fail("expected NotAnInteger")
  }
  assert_eq(value, 1.5)
  assert_true(err.message().contains("1.5 is not an exact 64-bit integer"))
  // Each number is read from its digits, and not from the nearest double.
  for
    (text, expected) in [
      ("1e2", 100),
      ("1.5e1", 15),
      ("1.50E+1", 15),
      ("100e-2", 1),
      ("-3.0", -3),
      ("0.0", 0),
      ("0e999999999999999999999", 0),
      ("-2147483648.0", -2147483648),
    ] {
    assert_eq(codec.decode(@signalr.HubValue::parse_json(text)), expected)
  }
  for
    text in [
      "1.0000000000000001", "0.99999999999999999", "1e-1", "1e-999", "15e-1",
    ] {
    let value = @signalr.HubValue::parse_json(text)
    assert_true(
      codec_error(() => ignore(codec.decode(value))) is Some(NotAnInteger(..)),
      msg=text,
    )
  }
  assert_eq(codec.decode(Int(2147483647L)), 2147483647)
  assert_eq(codec.decode(Int(-2147483648L)), -2147483648)
  assert_true(
    codec_error(() => ignore(codec.decode(Int(2147483648L))))
    is Some(IntegerOutOfRange(..)),
  )
  assert_true(
    codec_error(() => ignore(codec.decode(Int(-2147483649L))))
    is Some(IntegerOutOfRange(..)),
  )
  assert_true(
    codec_error(() => ignore(codec.decode(String("1"))))
    is Some(TypeMismatch(expected=Integer, found=String, ..)),
  )
  // These numbers round to a double that the range holds.
  let full = @signalr.int64_as_text()
  assert_eq(
    full.decode(@signalr.HubValue::parse_json("-9223372036854775808")),
    -9223372036854775807L - 1L,
  )
  for text in ["-9223372036854775809", "18446744073709551616"] {
    let value = @signalr.HubValue::parse_json(text)
    assert_true(
      codec_error(() => ignore(full.decode(value))) is Some(NotAnInteger(..)),
      msg=text,
    )
  }
  let above = @signalr.HubValue::parse_json("9223372036854775808")
  assert_true(
    codec_error(() => ignore(full.decode(above))) is Some(IntegerOutOfRange(..)),
  )
}

///|
test "doubles are finite and read integers" {
  let codec = @signalr.double()
  assert_eq(codec.decode(Int(2L)), 2.0)
  assert_eq(codec.decode(@signalr.HubValue::parse_json("2.50e1")), 25.0)
  assert_eq(codec.decode(@signalr.HubValue::parse_json("1e300")), 1.0e300)
  assert_eq(codec.decode(codec.encode(0.25)), 0.25)
  assert_true(
    codec_error(() => ignore(codec.encode(@double.not_a_number)))
    is Some(NotFinite(..)),
  )
}

///|
test "scalar codecs reject the wrong kind of value" {
  assert_true(
    codec_error(() => ignore(@signalr.bool().decode(Null)))
    is Some(TypeMismatch(expected=Bool, found=Null, ..)),
  )
  assert_true(
    codec_error(() => ignore(@signalr.unit().decode(Int(0L))))
    is Some(TypeMismatch(expected=Null, ..)),
  )
  assert_true(
    codec_error(() => ignore(@signalr.array(@signalr.int()).decode(Null)))
    is Some(TypeMismatch(expected=Array, ..)),
  )
  assert_true(
    codec_error(() => ignore(chat_message.decode(Null)))
    is Some(TypeMismatch(expected=Map, ..)),
  )
  assert_eq(@signalr.hub_value().decode(Int(1L)), Int(1L))
}

///|
test "map gives a codec through two total functions" {
  let codec = @signalr.int().map(n => n.to_string(), text => text.length())
  assert_eq(codec.decode(Int(7L)), "7")
  assert_eq(codec.encode("888"), Int(3L))
}

///|
test "a record constructor that raises gives Rejected at the record path" {
  let codec = @signalr.record1(
    text => UserName::parse(text),
    @signalr.field("text", @signalr.string(), (u : UserName) => u.text),
  )
  let value = @signalr.HubValue::Map(
    @signalr.HubMap::new([("text", String(""))]),
  )
  let error = codec_error(() => ignore(codec.decode(value)))
  guard error is Some(Rejected(path~, cause~)) else {
    fail("expected Rejected")
  }
  assert_eq(path.to_string(), "$")
  assert_true(cause is EmptyUserName)
}

///|
test "a record with two fields of one property name raises Rejected on encode" {
  let codec = @signalr.record2(
    (a, b) => (a, b),
    @signalr.field("name", @signalr.string(), r => r.0),
    @signalr.field("other", @signalr.string(), r => r.1, property="name"),
  )
  let error = codec_error(() => ignore(codec.encode(("a", "b"))))
  guard error is Some(Rejected(cause~, ..)) else { fail("expected Rejected") }
  assert_true(cause is @signalr.HubValueError::DuplicateKey(key="name"))
}

///|
test "a wire value of two different enum cases is rejected" {
  let number = try {
    ignore(@signalr.EnumMapping::new([(Low, 1), (Normal, 2), (High, 1)]))
    None
  } catch {
    err => Some(err)
  }
  guard number is Some(AmbiguousValue(value~) as err) else {
    fail("expected an ambiguous value")
  }
  assert_eq(value, "1")
  assert_true(err.message().contains("1"))
  let name = try {
    ignore(@signalr.EnumMapping::new([(Low, "low"), (High, "low")]))
    false
  } catch {
    AmbiguousValue(value~) => value == "low"
  }
  assert_true(name)
  // One case with two wire values, and two names that differ only in case.
  let aliases = @signalr.enum_numbers(
    @signalr.EnumMapping::new([(Low, 1), (Low, 5), (High, 2)]),
  )
  assert_eq(aliases.encode(Low), Int(1L))
  assert_eq(aliases.decode(Int(5L)), Low)
  let names = @signalr.enum_names(
    @signalr.EnumMapping::new([(Low, "a"), (High, "A")]),
  )
  for priority in [Low, High] {
    assert_eq(names.decode(names.encode(priority)), priority)
  }
}

///|
test "a value that encodes as null inside an option is an error, and not None" {
  let nested = @signalr.option(@signalr.option(@signalr.int()))
  assert_eq(nested.decode(nested.encode(Some(Some(3)))), Some(Some(3)))
  assert_eq(nested.decode(nested.encode(None)), None)
  let error = codec_error(() => ignore(nested.encode(Some(None))))
  guard error is Some(NullInOption(path~)) else {
    fail("expected NullInOption")
  }
  assert_eq(path.to_string(), "$")
}
