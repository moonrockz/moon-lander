///|
test "the JSON protocol is accepted with an empty response" {
  let request = @signalr.HandshakeRequest::parse(
    "{\"protocol\":\"json\",\"version\":1}",
  )
  assert_eq(request, @signalr.HandshakeRequest::json())
  let response = @signalr.HandshakeResponse::for_request(request)
  assert_eq(response, Accepted)
  assert_eq(response.to_frame(), "{}\u{1E}")
  assert_eq(
    @signalr.HandshakeRequest::json().to_frame(),
    "{\"protocol\":\"json\",\"version\":1}\u{1E}",
  )
}

///|
test "an unsupported protocol is refused with an error that names it" {
  let request = @signalr.HandshakeRequest::parse(
    "{\"protocol\":\"messagepack\",\"version\":1}",
  )
  let response = @signalr.HandshakeResponse::for_request(request)
  guard response is Refused(error) else { fail("expected a refusal") }
  assert_true(error.contains("messagepack"))
  assert_eq(
    response.to_frame(),
    "{\"error\":\"The protocol 'messagepack' is not supported.\"}\u{1E}",
  )
  let other_version = @signalr.HandshakeResponse::for_request({
    protocol: "json",
    version: 2,
  })
  assert_true(other_version is Refused(text) && text.contains("version 2"))
}

///|
test "handshake readers ignore unknown properties and check the fields" {
  assert_eq(@signalr.HandshakeResponse::parse("{\"minorVersion\":0}"), Accepted)
  assert_eq(
    @signalr.HandshakeResponse::parse("{\"error\":\"no\"}"),
    Refused("no"),
  )
  let missing = try {
    ignore(@signalr.HandshakeRequest::parse("{\"protocol\":\"json\"}"))
    None
  } catch {
    err => Some(err)
  }
  assert_true(missing is Some(MissingField(field="version")))
  let wrong = try {
    ignore(
      @signalr.HandshakeRequest::parse(
        "{\"protocol\":\"json\",\"version\":\"1\"}",
      ),
    )
    None
  } catch {
    err => Some(err)
  }
  assert_true(wrong is Some(WrongFieldType(field="version", ..)))
}
