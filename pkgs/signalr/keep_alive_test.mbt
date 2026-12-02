///|
fn open_timers() -> @signalr.KeepAlive {
  @signalr.KeepAlive::new(0L).handshake_completed(0L)
}

///|
test "an idle connection sends one Ping after the keep-alive interval" {
  let timers = open_timers()
  assert_eq(timers.action(14999L), WaitUntil(15000L))
  assert_eq(timers.action(15000L), SendPing)
  let timers = timers.sent(15000L)
  // After the Ping, the next action waits again.
  assert_eq(timers.action(15001L), WaitUntil(30000L))
}

///|
test "a silent client times out after the client timeout" {
  let timers = open_timers().sent(15000L)
  assert_eq(timers.action(29999L), WaitUntil(30000L))
  assert_eq(timers.action(30000L), TimedOut)
  // A message from the client moves the timeout.
  let timers = timers.received(20000L)
  assert_eq(timers.action(30000L), SendPing)
  assert_eq(timers.sent(30000L).action(30000L), WaitUntil(45000L))
  assert_eq(timers.sent(30000L).action(50000L), TimedOut)
}

///|
test "no handshake in the handshake timeout" {
  let timers = @signalr.KeepAlive::new(1000L)
  assert_eq(timers.action(15999L), WaitUntil(16000L))
  assert_eq(timers.action(16000L), HandshakeTimedOut)
  // A completed handshake stops the handshake timer; the keep-alive runs.
  assert_eq(timers.handshake_completed(5000L).action(15999L), WaitUntil(16000L))
  assert_eq(
    timers.handshake_completed(5000L).sent(5000L).action(16000L),
    WaitUntil(20000L),
  )
}

///|
test "the limits of the timers are parsed values" {
  let timers = @signalr.KeepAlive::new(
    0L,
    interval=@signalr.TimeLimit::milliseconds(100L),
    timeout=@signalr.TimeLimit::milliseconds(250L),
    handshake_timeout=@signalr.TimeLimit::milliseconds(50L),
  )
  assert_eq(timers.action(50L), HandshakeTimedOut)
  let open = timers.handshake_completed(0L)
  assert_eq(open.action(100L), SendPing)
  assert_eq(open.sent(100L).action(250L), TimedOut)
  let invalid = try {
    ignore(@signalr.TimeLimit::milliseconds(0L))
    None
  } catch {
    err => Some(err)
  }
  assert_true(invalid is Some(NotPositiveTime(milliseconds=0L)))
  assert_eq(@signalr.TimeLimit::milliseconds(1L).to_milliseconds(), 1L)
  let size = try {
    ignore(@signalr.SizeLimit::bytes(0))
    None
  } catch {
    err => Some(err)
  }
  assert_true(size is Some(NotPositiveSize(bytes=0)))
}

///|
/// A Ping-like Invocation of exactly `size` bytes.
fn message_of_size(size : Int32) -> String {
  let head = "{\"type\":1,\"target\":\"a\",\"arguments\":[\""
  let tail = "\"]}"
  head + "x".repeat(size - head.length() - tail.length()) + tail
}

///|
test "a message at the size limit is read and a larger one closes" {
  let (state, _) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"json\",\"version\":1}\u{1E}",
  )
  let at_limit = message_of_size(32768)
  assert_eq(@signalr.utf8_length(at_limit), 32768)
  let (state, outputs) = state.receive(at_limit + "\u{1E}")
  assert_true(outputs is [Dispatch(_)])
  let (state, outputs) = state.receive(message_of_size(32769) + "\u{1E}")
  assert_true(outputs[0] is Violation(MessageTooLarge(limit=32768, size=32769)))
  assert_true(
    outputs is [_, Send(text), Closed] &&
    text.contains("the maximum message size is 32768 bytes"),
  )
  assert_true(state.is_closed())
  // An incomplete message over the limit also closes.
  let (open, _) = @signalr.ProtocolState::server(
    max_message_size=@signalr.SizeLimit::bytes(40),
  ).receive("{\"protocol\":\"json\",\"version\":1}\u{1E}")
  let (closed, outputs) = open.receive(
    "{\"type\":1,\"target\":\"abcdefghijklmnopqrstuvwxyz\"",
  )
  assert_true(outputs[0] is Violation(MessageTooLarge(limit=40, ..)))
  assert_true(closed.is_closed())
  // UTF-8 bytes count, not characters.
  assert_eq(@signalr.utf8_length("aé😀"), 7)
}

///|
test "the size limit is for each message, and not for a frame of many messages" {
  let (state, _) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"json\",\"version\":1}\u{1E}",
  )
  let call = message_of_size(70) + "\u{1E}"
  let (state, outputs) = state.receive(call.repeat(3000))
  assert_eq(outputs.length(), 3000)
  assert_true(state.is_open())
}
