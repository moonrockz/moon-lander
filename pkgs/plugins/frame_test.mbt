///|
/// Decode a whole frame from its bytes.
fn decode(
  bytes : Bytes,
  limit~ : @plugins.FrameLimit = @plugins.FrameLimit::default(),
) -> @plugins.Frame raise @plugins.FrameError {
  let header = @plugins.FrameHeader::decode(
    bytes[:@plugins.FRAME_HEADER_LENGTH],
    limit,
  )
  header.decode_body(bytes[@plugins.FRAME_HEADER_LENGTH:].to_owned())
}

///|
/// The error of `f`, or `None` when it succeeds.
fn[T] attempt(f : () -> T raise @plugins.FrameError) -> @plugins.FrameError? {
  try {
    ignore(f())
    None
  } catch {
    error => Some(error)
  }
}

///|
fn hex(bytes : Bytes) -> String {
  let digits = "0123456789abcdef"
  let out = StringBuilder()
  for byte in bytes {
    out.write_char(digits[byte.to_int() / 16].to_char().unwrap())
    out.write_char(digits[byte.to_int() % 16].to_char().unwrap())
  }
  out.to_string()
}

///|
test "each frame kind has fixed bytes" {
  let frames : Array[@plugins.Frame] = [
    Call(Handle, b"ab"),
    Reply(Rejected, b"no"),
    Log(Warning, "hi"),
    Wake,
  ]
  inspect(
    frames.map(frame => hex(frame.encode())).join("\n"),
    content=(
      #|4d4c57460100010002000000020000006162
      #|4d4c57460100020001000000020000006e6f
      #|4d4c57460100030003000000020000006869
      #|4d4c5746010004000000000000000000
    ),
  )
}

///|
test "each frame decodes to itself" {
  let frames : Array[@plugins.Frame] = [
    Call(Describe, b""),
    Call(Stop, b"\x02\x00\x00\x00"),
    Reply(Success, b"\x00\x01\x02"),
    Reply(Failure, b"bad"),
    Log(Trace, "t"),
    Log(Error, "e\u{00e9}"),
    Wake,
  ]
  for frame in frames {
    assert_eq(decode(frame.encode()), frame)
  }
}

///|
test "a critical log entry goes as an error entry" {
  assert_eq(
    decode(@plugins.Frame::Log(Critical, "x").encode()),
    Log(Error, "x"),
  )
}

///|
test "plain text on standard output is not a frame" {
  guard attempt(() => decode(b"hello, world!!!!")) is Some(error) else {
    fail("the text decoded")
  }
  assert_true(error is WrongMark(0x6c6c6568), msg=error.message())
  assert_eq(
    error.message(),
    "the frame does not start with the mark MLWF (found 0x6c6c6568); a worker must not write other text to standard output",
  )
}

///|
test "a frame of another version names both versions" {
  let bytes = @plugins.Frame::Wake.encode().to_array()
  bytes[4] = 2
  guard attempt(() => decode(Bytes::from_array(bytes))) is Some(error) else {
    fail("the frame decoded")
  }
  assert_eq(
    error.message(),
    "the frame has version 2; this host supports version 1",
  )
}

///|
test "a header with a length over the limit fails before the body" {
  // A reply header of 20 MiB with no body: the header alone is refused.
  let header = Bytes::from_array([
    0x4d, 0x4c, 0x57, 0x46, 0x01, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x40, 0x01,
  ])
  guard attempt(() => {
      @plugins.FrameHeader::decode(header[:], @plugins.FrameLimit::default())
    })
    is Some(error) else {
    fail("the header decoded")
  }
  assert_true(
    error is TooLong(length=20971520, limit=16777216),
    msg=error.message(),
  )
  let small = @plugins.FrameLimit::bytes(2)
  let reply = @plugins.Frame::Reply(Success, b"abc").encode()
  assert_true(
    attempt(() => decode(reply, limit=small))
    is Some(TooLong(length=3, limit=2)),
  )
  assert_eq(
    decode(reply, limit=@plugins.FrameLimit::bytes(3)),
    Reply(Success, b"abc"),
  )
}

///|
test "a frame limit is from 1 byte to 1 GiB" {
  assert_eq(@plugins.FrameLimit::bytes(1).to_bytes(), 1)
  assert_eq(@plugins.FrameLimit::bytes(1073741824).to_bytes(), 1073741824)
  assert_eq(@plugins.FrameLimit::default().to_bytes(), 16777216)
  for count in [0, -1, 1073741825] {
    let refused = try {
      ignore(@plugins.FrameLimit::bytes(count))
      false
    } catch {
      InvalidLimit(found) => found == count
      _ => false
    }
    assert_true(refused, msg="the limit \{count}")
  }
}

///|
test "a frame with an unknown kind or code does not decode" {
  let wake = @plugins.Frame::Wake.encode().to_array()
  wake[6] = 9
  let errors = []
  errors.push(attempt(() => decode(Bytes::from_array(wake))))
  let call = @plugins.Frame::Call(Describe, b"").encode().to_array()
  call[8] = 5
  errors.push(attempt(() => decode(Bytes::from_array(call))))
  let log = @plugins.Frame::Log(Trace, "").encode().to_array()
  log[8] = 5
  errors.push(attempt(() => decode(Bytes::from_array(log))))
  let text = @plugins.Frame::Log(Trace, "x").encode().to_array()
  text[16] = 0xff
  errors.push(attempt(() => decode(Bytes::from_array(text))))
  inspect(
    errors
    .map(result => {
      match result {
        None => "decoded"
        Some(error) => error.message()
      }
    })
    .join("\n"),
    content=(
      #|the frame kind 9 is not known
      #|the code 5 of a call frame is not known
      #|the code 5 of a log frame is not known
      #|the text of a log frame is not valid UTF-8
    ),
  )
}

///|
test "a body of another length than the header does not decode" {
  let bytes = @plugins.Frame::Reply(Success, b"abc").encode()
  let header = @plugins.FrameHeader::decode(
    bytes[:16],
    @plugins.FrameLimit::default(),
  )
  assert_eq(header.length(), 3)
  assert_true(header.kind() is Reply)
  assert_true(
    attempt(() => header.decode_body(b"ab"))
    is Some(WrongBodyLength(expected=3, actual=2)),
  )
}
