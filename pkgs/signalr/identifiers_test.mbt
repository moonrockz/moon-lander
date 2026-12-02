///|
/// The rule that `parse` breaks for `text`, or `None` when it parses. The error
/// must name `kind`.
fn broken_rule(
  kind : @signalr.IdentifierKind,
  parse : (String) -> Unit raise @signalr.IdentifierError,
  text : String,
) -> @signalr.IdentifierRule? raise {
  try {
    parse(text)
    None
  } catch {
    InvalidIdentifier(kind=failed, rule~, ..) => {
      assert_eq(failed, kind)
      Some(rule)
    }
  }
}

///|
test "invocation and stream IDs have 1 to 128 characters" {
  let invocation = text => ignore(@signalr.InvocationId::parse(text))
  let stream = text => ignore(@signalr.StreamId::parse(text))
  for case in [(@signalr.InvocationId, invocation), (StreamId, stream)] {
    let (kind, parse) = case
    assert_true(broken_rule(kind, parse, "1") is None)
    assert_true(broken_rule(kind, parse, "a".repeat(128)) is None)
    assert_true(broken_rule(kind, parse, "é".repeat(128)) is None)
    assert_true(broken_rule(kind, parse, "") is Some(Empty))
    assert_true(
      broken_rule(kind, parse, "a".repeat(129))
      is Some(TooLong(limit=128, length=129)),
    )
    assert_true(
      broken_rule(kind, parse, "a\u{1F}b") is Some(CharNotAllowed('\u{1F}')),
    )
    assert_true(
      broken_rule(kind, parse, "a\u{7F}") is Some(CharNotAllowed('\u{7F}')),
    )
    assert_true(broken_rule(kind, parse, "a b") is None)
  }
  assert_eq(@signalr.InvocationId::from_counter(42).to_string(), "42")
  assert_eq(@signalr.StreamId::from_counter(0).to_string(), "0")
}

///|
test "method names have 1 to 128 characters and no space" {
  let parse = text => ignore(@signalr.MethodName::parse(text))
  assert_true(broken_rule(MethodName, parse, "sendMessage") is None)
  assert_true(broken_rule(MethodName, parse, "x".repeat(128)) is None)
  assert_true(
    broken_rule(MethodName, parse, "x".repeat(129))
    is Some(TooLong(limit=128, length=129)),
  )
  assert_true(broken_rule(MethodName, parse, "") is Some(Empty))
  assert_true(
    broken_rule(MethodName, parse, "send message") is Some(CharNotAllowed(' ')),
  )
  assert_true(
    broken_rule(MethodName, parse, "send\tmessage")
    is Some(CharNotAllowed('\t')),
  )
}

///|
test "hub names start with a letter and use letters, digits, - and _" {
  let parse = text => ignore(@signalr.HubName::parse(text))
  for text in ["chat", "Chat", "a", "z9", "chat-room_2"] {
    assert_true(broken_rule(HubName, parse, text) is None)
  }
  assert_true(broken_rule(HubName, parse, "") is Some(Empty))
  for first in ['0', '9', '-', '_', '@', '[', '`', '{'] {
    assert_true(
      broken_rule(HubName, parse, "\{first}chat")
      is Some(FirstCharNotAllowed(found)) &&
      found == first,
    )
  }
  for char in ['/', ':', '.', ' ', '@', '[', '`', '{'] {
    assert_true(
      broken_rule(HubName, parse, "a\{char}b") is Some(CharNotAllowed(found)) &&
      found == char,
    )
  }
  assert_true(broken_rule(HubName, parse, "a".repeat(128)) is None)
  assert_true(
    broken_rule(HubName, parse, "a".repeat(129))
    is Some(TooLong(limit=128, length=129)),
  )
}

///|
test "connection IDs, user IDs and group names have 1 to 256 characters" {
  let connection = text => ignore(@signalr.ConnectionId::parse(text))
  let user = text => ignore(@signalr.UserId::parse(text))
  let group = text => ignore(@signalr.GroupName::parse(text))
  for
    case in [
      (@signalr.ConnectionId, connection),
      (UserId, user),
      (GroupName, group),
    ] {
    let (kind, parse) = case
    assert_true(broken_rule(kind, parse, "a".repeat(256)) is None)
    assert_true(
      broken_rule(kind, parse, "a".repeat(257))
      is Some(TooLong(limit=256, length=257)),
    )
    assert_true(broken_rule(kind, parse, "") is Some(Empty))
    assert_true(broken_rule(kind, parse, "a\nb") is Some(CharNotAllowed('\n')))
  }
  // A user ID and a group name can hold a space; a connection ID cannot.
  assert_true(broken_rule(UserId, user, "Ana Silva") is None)
  assert_true(broken_rule(GroupName, group, "room 1") is None)
  assert_true(
    broken_rule(ConnectionId, connection, "a b") is Some(CharNotAllowed(' ')),
  )
}

///|
test "a connection token prints [REDACTED]" {
  let token = @signalr.ConnectionToken::parse("s3cr3t-token")
  assert_eq(token.to_string(), "[REDACTED]")
  assert_eq("\{token}", "[REDACTED]")
  assert_false(@debug.to_string(token).contains("s3cr3t"))
  assert_eq(token.expose(), "s3cr3t-token")
  assert_true(token == @signalr.ConnectionToken::parse("s3cr3t-token"))
}

///|
test "a parse error of a connection token does not hold the token" {
  let text = "secret token"
  let error = try {
    ignore(@signalr.ConnectionToken::parse(text))
    None
  } catch {
    err => Some(err)
  }
  guard error is Some(InvalidIdentifier(kind~, text=shown, rule~) as err) else {
    fail("expected an error")
  }
  assert_eq(kind, ConnectionToken)
  assert_eq(shown, "[REDACTED]")
  assert_eq(rule, CharNotAllowed(' '))
  assert_false(err.message().contains("secret"))
  assert_false(@debug.to_string(err).contains("secret"))
  assert_true(
    (try {
      ignore(@signalr.ConnectionToken::parse("a".repeat(257)))
      None
    } catch {
      InvalidIdentifier(rule~, ..) => Some(rule)
    })
    is Some(TooLong(limit=256, length=257)),
  )
}

///|
test "endpoint paths start with / and have nonempty segments" {
  let parse = text => ignore(@signalr.EndpointPath::parse(text))
  for text in ["/chat", "/hubs/chat", "/a", "/a-b.c_d~e/F9"] {
    assert_true(broken_rule(EndpointPath, parse, text) is None)
  }
  assert_true(broken_rule(EndpointPath, parse, "chat") is Some(NoLeadingSlash))
  assert_true(broken_rule(EndpointPath, parse, "") is Some(Empty))
  for text in ["/", "//chat", "/chat/", "/hubs//chat"] {
    assert_true(broken_rule(EndpointPath, parse, text) is Some(EmptySegment))
  }
  for char in ['?', '#', ' ', '%', ':', '@', 'é'] {
    assert_true(
      broken_rule(EndpointPath, parse, "/a\{char}b")
      is Some(CharNotAllowed(found)) &&
      found == char,
    )
  }
  let path = @signalr.EndpointPath::parse("/chat")
  assert_eq(path.negotiate(), "/chat/negotiate")
  assert_true(broken_rule(EndpointPath, parse, "/" + "a".repeat(255)) is None)
  assert_true(
    broken_rule(EndpointPath, parse, "/" + "a".repeat(256))
    is Some(TooLong(limit=256, length=257)),
  )
}

///|
test "the error message names the text and the rule" {
  let message = try {
    ignore(@signalr.EndpointPath::parse("chat"))
    ""
  } catch {
    err => err.message()
  }
  assert_eq(
    message, "Invalid endpoint path \"chat\": the path must start with '/'",
  )
  let message = try {
    ignore(@signalr.InvocationId::parse("a".repeat(129)))
    ""
  } catch {
    err => err.message()
  }
  assert_true(message.contains("the text has 129 characters; the limit is 128"))
}
