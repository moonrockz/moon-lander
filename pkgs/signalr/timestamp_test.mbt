///|
fn timestamp_rule(text : String) -> @signalr.TimestampRule? raise {
  try {
    ignore(@signalr.Timestamp::parse(text))
    None
  } catch {
    InvalidTimestamp(input~, rule~) => {
      assert_eq(input, text)
      Some(rule)
    }
  }
}

///|
test "timestamps read RFC 3339 text and write UTC text" {
  let cases = [
    ("2026-12-01T10:15:00Z", "2026-12-01T10:15:00Z"),
    ("2026-12-01T11:15:00+01:00", "2026-12-01T10:15:00Z"),
    ("2026-12-01T05:15:00-05:00", "2026-12-01T10:15:00Z"),
    ("2026-12-01T10:15:00.5Z", "2026-12-01T10:15:00.5Z"),
    ("2026-12-01T10:15:00.1234567Z", "2026-12-01T10:15:00.1234567Z"),
    ("2026-12-01T10:15:00.120Z", "2026-12-01T10:15:00.12Z"),
    ("1970-01-01T00:00:00Z", "1970-01-01T00:00:00Z"),
    ("1969-12-31T23:59:59Z", "1969-12-31T23:59:59Z"),
    ("2024-02-29T00:00:00Z", "2024-02-29T00:00:00Z"),
    ("2000-02-29T12:00:00Z", "2000-02-29T12:00:00Z"),
    ("0001-01-01T00:00:00Z", "0001-01-01T00:00:00Z"),
    ("9999-12-31T23:59:59.9999999Z", "9999-12-31T23:59:59.9999999Z"),
  ]
  for case in cases {
    assert_eq(@signalr.Timestamp::parse(case.0).to_string(), case.1)
  }
  assert_eq(
    @signalr.Timestamp::parse("1970-01-01T00:00:01Z").unix_seconds(),
    1L,
  )
  assert_eq(
    @signalr.Timestamp::parse("1969-12-31T23:59:59Z").unix_seconds(),
    -1L,
  )
  assert_eq(
    @signalr.Timestamp::parse("1970-01-01T00:00:00.0000001Z").nanoseconds(),
    100,
  )
}

///|
test "timestamps reject fields out of range" {
  assert_true(
    timestamp_rule("0000-01-01T00:00:00Z") is Some(FieldOutOfRange(Year)),
  )
  assert_true(
    timestamp_rule("2026-00-01T00:00:00Z") is Some(FieldOutOfRange(Month)),
  )
  assert_true(
    timestamp_rule("2026-13-01T00:00:00Z") is Some(FieldOutOfRange(Month)),
  )
  assert_true(
    timestamp_rule("2026-12-00T00:00:00Z") is Some(FieldOutOfRange(Day)),
  )
  assert_true(
    timestamp_rule("2026-12-32T00:00:00Z") is Some(FieldOutOfRange(Day)),
  )
  assert_true(
    timestamp_rule("2026-02-29T00:00:00Z") is Some(FieldOutOfRange(Day)),
  )
  assert_true(
    timestamp_rule("1900-02-29T00:00:00Z") is Some(FieldOutOfRange(Day)),
  )
  assert_true(
    timestamp_rule("2026-04-31T00:00:00Z") is Some(FieldOutOfRange(Day)),
  )
  assert_true(
    timestamp_rule("2026-12-01T24:00:00Z") is Some(FieldOutOfRange(Hour)),
  )
  assert_true(
    timestamp_rule("2026-12-01T23:60:00Z") is Some(FieldOutOfRange(Minute)),
  )
  assert_true(
    timestamp_rule("2026-12-01T23:59:60Z") is Some(FieldOutOfRange(Second)),
  )
  assert_true(
    timestamp_rule("2026-12-01T23:59:59+24:00")
    is Some(FieldOutOfRange(OffsetHour)),
  )
  assert_true(
    timestamp_rule("2026-12-01T23:59:59+23:60")
    is Some(FieldOutOfRange(OffsetMinute)),
  )
}

///|
test "timestamps reject other forms, more than 7 digits and instants out of range" {
  for
    text in [
      "", "2026-12-01", "2026-12-01T10:15:00", "2026-12-01 10:15:00Z", "2026-12-01T10:15Z",
      "2026-12-01T10:15:00.Z", "2026-12-01T10:15:00z", "2026-12-01T10:15:00+0100",
      "2026-12-01T10:15:00Zx", "26-12-01T10:15:00Z", "2026-1a-01T10:15:00Z",
    ] {
    assert_true(timestamp_rule(text) is Some(Syntax))
  }
  assert_true(
    timestamp_rule("2026-12-01T10:15:00.12345678Z") is Some(TooPrecise),
  )
  assert_true(timestamp_rule("0001-01-01T00:00:00+00:01") is Some(OutOfRange))
  assert_true(timestamp_rule("9999-12-31T23:59:59-00:01") is Some(OutOfRange))
  assert_true(timestamp_rule("0001-01-01T00:01:00+00:01") is None)
}

///|
test "timestamps from Unix seconds check the range and the precision" {
  let rule = (seconds : Int64, nanoseconds : Int32) => {
    try {
      ignore(@signalr.Timestamp::from_unix(seconds, nanoseconds~))
      None
    } catch {
      InvalidTimestamp(rule~, ..) => Some(rule)
    }
  }
  assert_true(rule(0L, 0) is None)
  assert_true(rule(0L, 999_999_900) is None)
  assert_true(
    rule(0L, 1_000_000_000) is Some(InvalidNanoseconds(1_000_000_000)),
  )
  assert_true(rule(0L, -100) is Some(InvalidNanoseconds(-100)))
  assert_true(rule(0L, 150) is Some(InvalidNanoseconds(150)))
  assert_true(rule(-62135596800L, 0) is None)
  assert_true(rule(-62135596801L, 0) is Some(OutOfRange))
  assert_true(rule(253402300799L, 0) is None)
  assert_true(rule(253402300800L, 0) is Some(OutOfRange))
  let instant = @signalr.Timestamp::from_unix(1796120100L)
  assert_eq(instant.to_string(), "2026-12-01T10:15:00Z")
  assert_true(instant == @signalr.Timestamp::parse("2026-12-01T10:15:00Z"))
  assert_true(
    instant < @signalr.Timestamp::parse("2026-12-01T10:15:00.0000001Z"),
  )
}
