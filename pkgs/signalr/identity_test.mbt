///|
test "a request target in a log shows no token" {
  assert_eq(
    @signalr.redact_target("/chat?id=t1&access_token=abc"),
    "/chat?id=[REDACTED]&access_token=[REDACTED]",
  )
  assert_eq(
    @signalr.redact_target("/chat?%69d=t1&Access_Token=abc&tenant=a&id"),
    "/chat?%69d=[REDACTED]&Access_Token=[REDACTED]&tenant=a&id=[REDACTED]",
  )
  assert_eq(@signalr.redact_target("/chat/negotiate"), "/chat/negotiate")
}

///|
test "an identity holds an optional user ID and claims" {
  let nobody = @signalr.Identity::anonymous()
  assert_eq(nobody.user_id(), None)
  let ana = @signalr.Identity::user(@signalr.UserId::parse("ana"), claims=[
    ("role", "admin"),
    ("role", "author"),
  ])
  assert_eq(ana.user_id(), Some(@signalr.UserId::parse("ana")))
  assert_true(ana.has_claim("role", "author"))
  assert_false(ana.has_claim("role", "reader"))
  assert_eq(ana.claims().collect().length(), 2)
  let error = try {
    ignore(@signalr.UserId::parse(""))
    None
  } catch {
    err => Some(err)
  }
  assert_true(
    error is Some(InvalidIdentifier(kind=UserId, text="", rule=Empty)),
  )
}

///|
test "credentials show no token" {
  let credentials : @signalr.Credentials = {
    token: Some(@signalr.AccessToken::parse("abc-secret")),
  }
  assert_false(@debug.to_string(credentials).contains("abc-secret"))
}
