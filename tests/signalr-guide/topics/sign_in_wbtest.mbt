///|
/// The error text that a client gets for a call.
async fn refusal(
  identity : @signalr.Identity,
  target : String,
  arguments : Array[@signalr.HubValue],
) -> String {
  let context = @hubs.Recorder::new().context(
    @signalr.ConnectionId::parse("1"),
    identity~,
  )
  try {
    secure_hub().invoke(context, call(target, arguments)) |> ignore
    "no error"
  } catch {
    @signalr.HubError(text) => text
    error => raise error
  }
}

///|
async test "the sign-in guide shows the refusals of a call" {
  let ana = @signalr.UserId::parse("ana")
  let user = @signalr.Identity::user(ana)
  let admin = @signalr.Identity::user(ana, claims=[("role", "admin")])
  assert_eq(
    refusal(user, "shutRoom", [String("lobby")]),
    "Failed to invoke 'shutRoom' because the call is not authorized",
  )
  assert_eq(refusal(admin, "shutRoom", [String("lobby")]), "no error")
  assert_eq(refusal(user, "whisper", [String("bob"), String("hi")]), "no error")
  assert_eq(
    refusal(user, "whisper", [String(""), String("hi")]),
    "Failed to invoke 'whisper': arguments[0]: the value is not valid",
  )
  assert_eq(
    refusal(@signalr.Identity::anonymous(), "whisper", [
      String("bob"),
      String("hi"),
    ]),
    "sign in first",
  )
}
