///|
fn main raise {
  // The contract, the session and a MoonBit plugin are pure, so they run on all
  // four targets.
  let ping = @library.EventName::parse("ping")
  let description = @library.Description::new(
    @library.PluginName::parse("pinger"),
    @library.PluginVersion::parse("1.0.0"),
    [ping],
  )
  let wake = @library.NextStep::Wake(@lander_core.TimeLimit::seconds(1))
  let plugin = @library.Service::new(description, (_, _) => {
    @library.RunningService::new(wake, handle=(_, payload) => (Idle, payload))
  }).instance(@library.PluginLog::new((_, _) => ()))
  let at = millis => @library.Instant::millis(millis)
  let (launch, describe) = @library.Launch::new(
    at(0),
    { limit: @lander_core.TimeLimit::seconds(5), enforcement: NotEnforced, },
    b"",
  )
  guard launch.answered(at(0), plugin.respond(Describe, describe.encode()))
    is Call(launch, start, None) else {
    fail("expected the start call")
  }
  guard launch.answered(at(0), plugin.respond(Start, start.encode()))
    is Started(session, None) else {
    fail("expected a session")
  }
  assert_eq(session.next_time(), Some(at(1000)))
  let (session, ticket) = session.send(at(1), ping, b"pong")
  guard session.next_call(at(1)) is (session, Some(request)) else {
    fail("expected one call")
  }
  let response = plugin.respond(request.operation(), request.encode())
  let (session, actions) = session.answered(at(2), response)
  assert_eq(actions, [Answer(ticket, b"pong")])
  assert_eq(session.next_time(), None)
  println("ok")
}
