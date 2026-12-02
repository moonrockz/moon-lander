///|
test "read a version 1 negotiate response" {
  let response = @signalr.NegotiateResponse::parse(
    (
      #|{"negotiateVersion":1,"connectionId":"abc","connectionToken":"tok123",
      #|"availableTransports":[{"transport":"WebSockets","transferFormats":["Text"]}]}
    ),
  )
  guard response is Connection(connection) else {
    fail("expected a connection")
  }
  assert_eq(connection.negotiate_version(), Version1)
  assert_eq(connection.connection_id.to_string(), "abc")
  assert_eq(connection.transport_id(), "tok123")
  assert_eq(connection.transports.length(), 1)
  assert_eq(connection.transports[0].transport, WebSockets)
  assert_eq(connection.transports[0].formats.iter().collect(), [
    @signalr.TransferFormat::Text,
  ])
}

///|
test "read the error and the redirect forms" {
  assert_eq(
    @signalr.NegotiateResponse::parse(
      "{\"error\":\"This connection is not allowed.\"}",
    ),
    Refused("This connection is not allowed."),
  )
  let redirect = @signalr.NegotiateResponse::parse(
    "{\"url\":\"https://other/chat\",\"accessToken\":\"jwt.part.sig\"}",
  )
  guard redirect is Redirect(url~, access_token=Some(token)) else {
    fail("expected a redirect")
  }
  assert_eq(url, "https://other/chat")
  assert_eq(token.expose(), "jwt.part.sig")
  assert_false(@debug.to_string(redirect).contains("jwt.part.sig"))
}

///|
test "a negotiate reader ignores unknown properties" {
  let response = @signalr.NegotiateResponse::parse(
    (
      #|{"negotiateVersion":1,"connectionId":"abc","connectionToken":"t",
      #|"useStatefulReconnect":true,"availableTransports":[]}
    ),
  )
  assert_true(response is Connection(_))
}

///|
test "version 0 has no token and connects with the connection ID" {
  let response = @signalr.NegotiateResponse::parse(
    "{\"connectionId\":\"abc\",\"availableTransports\":[]}",
  )
  guard response is Connection(connection) else {
    fail("expected a connection")
  }
  assert_eq(connection.negotiate_version(), Version0)
  assert_eq(connection.token, Version0)
  assert_eq(connection.transport_id(), "abc")
  // Version 1 needs a token.
  let missing = try {
    ignore(
      @signalr.NegotiateResponse::parse(
        "{\"negotiateVersion\":1,\"connectionId\":\"abc\"}",
      ),
    )
    None
  } catch {
    err => Some(err)
  }
  assert_true(missing is Some(MissingField(field="connectionToken")))
}

///|
test "the debug view of a negotiate result hides the token" {
  let response = @signalr.NegotiateResponse::parse(
    "{\"negotiateVersion\":1,\"connectionId\":\"conn-1\",\"connectionToken\":\"secret-token\"}",
  )
  let text = @debug.to_string(response)
  assert_true(text.contains("conn-1"))
  assert_false(text.contains("secret-token"))
  assert_true(text.contains("[REDACTED]"))
}

///|
test "a server writes the negotiate response" {
  let connection : @signalr.NegotiatedConnection = {
    connection_id: @signalr.ConnectionId::parse("id1"),
    token: Version1(@signalr.ConnectionToken::parse("tok1")),
    transports: ReadOnlyArray::from_array([
      @signalr.AvailableTransport::websockets(),
    ]),
  }
  let response : @signalr.NegotiateResponse = Connection(connection)
  let text = response.to_json_text()
  assert_eq(
    text, "{\"negotiateVersion\":1,\"connectionId\":\"id1\",\"connectionToken\":\"tok1\",\"availableTransports\":[{\"transport\":\"WebSockets\",\"transferFormats\":[\"Text\",\"Binary\"]}]}",
  )
  assert_eq(@signalr.NegotiateResponse::parse(text), response)
  let version0 : @signalr.NegotiateResponse = Connection({
    ..connection,
    token: Version0,
  })
  assert_false(version0.to_json_text().contains("connectionToken"))
}

///|
test "an access token is redacted" {
  let token = @signalr.AccessToken::parse("eyJhbGciOi.payload.sig")
  assert_eq(token.to_string(), "[REDACTED]")
  let error = try {
    ignore(@signalr.AccessToken::parse("bad token"))
    ""
  } catch {
    err => err.message()
  }
  assert_false(error.contains("bad token"))
  assert_true(error.contains("[REDACTED]"))
}

///|
test "a response of a later negotiate version reads as version 1" {
  let response = @signalr.NegotiateResponse::parse(
    "{\"negotiateVersion\":3,\"connectionId\":\"abc\",\"connectionToken\":\"t\"}",
  )
  guard response is Connection(connection) else {
    fail("expected a connection")
  }
  assert_eq(connection.negotiate_version(), Version1)
}
