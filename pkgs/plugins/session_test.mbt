///|
fn at(millis : Int64) -> @plugins.Instant {
  @plugins.Instant::millis(millis)
}

///|
fn after(millis : Int32) -> @plugins.NextStep raise {
  Wake(@lander_core.TimeLimit::millis(millis))
}

///|
fn limit(millis : Int32) -> @plugins.CallLimit raise {
  {
    limit: @lander_core.TimeLimit::millis(millis),
    enforcement: @plugins.NotEnforced,
  }
}

///|
fn count_event() -> @plugins.EventName raise {
  @plugins.EventName::parse("heartbeat.count")
}

///|
fn description() -> @plugins.Description raise {
  @plugins.Description::new(
    @plugins.PluginName::parse("heartbeat"),
    @plugins.PluginVersion::parse("0.1.0"),
    [count_event()],
  )
}

///|
fn response(reply : @plugins.Reply) -> @plugins.Response {
  reply.encode()
}

///|
fn next(step : @plugins.NextStep) -> @plugins.Response {
  response(Next(step))
}

///|
fn handled(step : @plugins.NextStep, reply : Bytes) -> @plugins.Response {
  response(Handled(step, reply))
}

///|
fn tick(millis : UInt64) -> @plugins.Request {
  Tick(@plugins.Uptime::millis(millis))
}

///|
fn handle(payload : Bytes) -> @plugins.Request raise {
  Handle(count_event(), payload)
}

///|
/// Take the next call and check it.
fn expect_call(
  session : @plugins.Session,
  now : Int64,
  request : @plugins.Request,
) -> @plugins.Session raise {
  let (session, call) = session.next_call(at(now))
  assert_eq(call, Some(request))
  session
}

///|
fn expect_no_call(session : @plugins.Session, now : Int64) -> Unit raise {
  assert_eq(session.next_call(at(now)).1, None)
}

///|
/// A launch that waits for the response of `start` since `at(now)`.
fn starting(now : Int64) -> @plugins.Launch raise {
  let (launch, request) = @plugins.Launch::new(at(now), limit(100), b"settings")
  assert_eq(request, Describe)
  guard launch.answered(at(now), response(Described(description())))
    is Call(launch, request, None) else {
    fail("expected the start call")
  }
  assert_eq(request, Start(b"settings"))
  launch
}

///|
/// A session that started at `at(0)` and whose `start` gave `first`.
fn started(first : @plugins.NextStep) -> @plugins.Session raise {
  guard starting(0).answered(at(0), next(first)) is Started(session, None) else {
    fail("expected a session")
  }
  session
}

///|
test "a start reply of 1 second gives no call at 999 ms and one tick at 1000 ms" {
  let session = started(after(1000))
  assert_eq(session.next_time(), Some(at(1000)))
  expect_no_call(session, 999)
  let session = expect_call(session, 1000, tick(1000))
  expect_no_call(session, 1001)
}

///|
/// The message of a description that the host refuses.
fn refused_description(json : Bytes) -> String raise {
  let (launch, _) = @plugins.Launch::new(at(0), limit(100), b"")
  guard launch.answered(at(0), { status: Success, body: json, })
    is Refused(failure, None) else {
    fail("expected a refusal with no start call")
  }
  failure.message()
}

///|
test "the host refuses an unsupported contract version before start" {
  inspect(
    refused_description(b"{\"contract\":2,\"name\":\"heartbeat\"}"),
    content="the operation 'describe' broke the contract: the plugin \"heartbeat\" uses contract version 2; this host supports only version 1",
  )
}

///|
test "the host refuses an empty plugin name before start" {
  inspect(
    refused_description(
      b"{\"contract\":1,\"name\":\"\",\"version\":\"1\",\"events\":[]}",
    ),
    content="the operation 'describe' broke the contract: Invalid plugin name \"\": the text is empty",
  )
}

///|
test "a failed start names the operation and the message" {
  let (launch, _) = @plugins.Launch::new(at(0), limit(100), b"")
  assert_eq(
    launch.broken(Trapped("unreachable")).message(),
    "the operation 'describe' gave no response: the plugin trapped: unreachable",
  )
  let launch = starting(0)
  assert_eq(
    launch.broken(Lost("exit code 3")).message(),
    "the operation 'start' gave no response: the connection to the plugin is lost: exit code 3",
  )
  guard launch.answered(at(0), response(Failed("no interval")))
    is Refused(failure, None) else {
    fail("expected a refusal")
  }
  assert_eq(failure.message(), "the operation 'start' failed: no interval")
}

///|
test "a late describe and a late start give warnings" {
  let (launch, _) = @plugins.Launch::new(at(0), limit(100), b"")
  guard launch.answered(at(101), response(Described(description())))
    is Call(launch, _, Some(late)) else {
    fail("expected a late call")
  }
  assert_eq((late.operation, late.elapsed.to_millis()), (Describe, 101))
  // The second call has its own limit, and 100 ms is not late.
  guard launch.answered(at(201), next(Idle)) is Started(_, None) else {
    fail("expected no warning")
  }
  guard launch.answered(at(202), next(Idle)) is Started(_, Some(late)) else {
    fail("expected a warning")
  }
  assert_eq((late.operation, late.elapsed.to_millis()), (Start, 101))
  // A late call that fails gives the failure and the warning.
  guard launch.answered(at(202), response(Failed("no")))
    is Refused(_, Some(late)) else {
    fail("expected a warning")
  }
  assert_eq(late.operation, Start)
}

///|
test "events that arrive during a tick run after it in arrival order" {
  let session = expect_call(started(after(1000)), 1000, tick(1000))
  let (session, a) = session.send(at(1010), count_event(), b"A")
  let (session, b) = session.send(at(1011), count_event(), b"B")
  expect_no_call(session, 1012)
  let (session, actions) = session.answered(at(1020), next(after(1000)))
  assert_eq(actions, [])
  let session = expect_call(session, 1020, handle(b"A"))
  let (session, actions) = session.answered(at(1030), handled(Idle, b"1"))
  assert_eq(actions, [Answer(a, b"1")])
  let session = expect_call(session, 1030, handle(b"B"))
  let (session, actions) = session.answered(at(1040), handled(Idle, b"2"))
  assert_eq(actions, [Answer(b, b"2")])
  expect_no_call(session, 5000)
}

///|
test "a due tick takes its place between two events" {
  let (session, a) = started(after(1000)).send(at(990), count_event(), b"A")
  let session = expect_call(session, 990, handle(b"A"))
  let (session, b) = session.send(at(995), count_event(), b"B")
  let (session, _) = session.send(at(1005), count_event(), b"C")
  // The rejected events do not change the next step, so the tick stays between
  // B and C.
  let rejected = response(Rejected("no"))
  let (session, actions) = session.answered(at(1010), rejected)
  guard actions is [Refuse(ticket, RejectedEvent(message="no", ..))] else {
    fail("expected a refusal")
  }
  assert_eq(ticket, a)
  let session = expect_call(session, 1010, handle(b"B"))
  let (session, actions) = session.answered(at(1015), rejected)
  guard actions is [Refuse(ticket, _)] else { fail("expected a refusal") }
  assert_eq(ticket, b)
  let session = expect_call(session, 1015, tick(1015))
  let (session, _) = session.answered(at(1020), next(Idle))
  ignore(expect_call(session, 1020, handle(b"C")))
}

///|
test "a sender that leaves while it waits does not reach the plugin" {
  let (session, a) = started(Idle).send(at(1), count_event(), b"A")
  let session = expect_call(session, 1, handle(b"A"))
  let (session, b) = session.send(at(2), count_event(), b"B")
  let (session, c) = session.send(at(3), count_event(), b"C")
  // The plugin already has A, so its call continues.
  let session = session.withdraw(b).withdraw(a)
  let (session, actions) = session.answered(at(4), handled(Idle, b"1"))
  assert_eq(actions, [Answer(a, b"1")])
  let session = expect_call(session, 4, handle(b"C"))
  let (_, actions) = session.answered(at(5), handled(Idle, b"2"))
  assert_eq(actions, [Answer(c, b"2")])
}

///|
test "a sender that leaves before the host takes the call does not reach an idle plugin" {
  let (session, a) = started(Idle).send(at(1), count_event(), b"A")
  expect_no_call(session.withdraw(a), 2)
}

///|
test "each tick reply of 1 second gives the next tick 1 second after the call" {
  let session = expect_call(started(after(1000)), 1000, tick(1000))
  assert_eq(session.next_time(), None)
  let (session, _) = session.answered(at(1200), next(after(1000)))
  assert_eq(session.next_time(), Some(at(2200)))
  expect_no_call(session, 2199)
  ignore(expect_call(session, 2200, tick(2200)))
}

///|
test "idle replaces an earlier wake time" {
  let (session, _) = started(after(1000)).send(at(500), count_event(), b"")
  let session = expect_call(session, 500, handle(b""))
  let (session, _) = session.answered(at(510), handled(Idle, b""))
  assert_eq(session.next_time(), None)
  expect_no_call(session, 5000)
}

///|
test "a next step also replaces a tick that became due during the call" {
  let (session, _) = started(after(1000)).send(at(950), count_event(), b"A")
  let session = expect_call(session, 950, handle(b"A"))
  let (session, _) = session.send(at(1010), count_event(), b"B")
  let (session, _) = session.answered(at(1020), handled(Idle, b""))
  let session = expect_call(session, 1020, handle(b"B"))
  let (session, _) = session.answered(at(1030), handled(Idle, b""))
  expect_no_call(session, 5000)
}

///|
test "a wake request gives one tick that a next step does not remove" {
  ignore(expect_call(started(Idle).wake(at(10)), 10, tick(10)))
  let (session, _) = started(Idle).send(at(10), count_event(), b"A")
  let session = expect_call(session, 10, handle(b"A"))
  let session = session.wake(at(11)).wake(at(12))
  let (session, _) = session.answered(at(20), handled(Idle, b""))
  let session = expect_call(session, 20, tick(20))
  let (session, _) = session.answered(at(30), next(Idle))
  expect_no_call(session, 5000)
}

///|
test "a wake request keeps the place of a tick that already waits" {
  let (session, _) = started(after(1000)).send(at(990), count_event(), b"A")
  let session = expect_call(session, 990, handle(b"A"))
  let (session, _) = session.send(at(1001), count_event(), b"B")
  let session = session.wake(at(1002))
  let (session, _) = session.answered(at(1010), handled(Idle, b""))
  let session = expect_call(session, 1010, tick(1010))
  let (session, _) = session.answered(at(1020), next(Idle))
  let session = expect_call(session, 1020, handle(b"B"))
  let (session, _) = session.answered(at(1030), handled(Idle, b""))
  expect_no_call(session, 5000)
}

///|
test "a wake time of zero breaks the contract and fails the plugin" {
  let session = expect_call(started(after(1000)), 1000, tick(1000))
  let (session, actions) = session.answered(at(1010), {
    status: Success,
    body: b"\x01\x00\x00\x00\x00\x00\x00\x00",
  })
  guard actions is [Fail(failure)] else { fail("expected a failure") }
  assert_eq(
    failure.message(),
    "the operation 'tick' broke the contract: the wake time 0 ms is not valid for this next step",
  )
  assert_true(session.end() is Some(Failed(_)))
}

///|
fn send_error(session : @plugins.Session, event : String) -> String raise {
  let event = @plugins.EventName::parse(event)
  try {
    ignore(session.send(at(9000), event, b""))
    "no error"
  } catch {
    error => error.message()
  }
}

///|
test "a finished plugin gets no more calls, and later events fail at the sender" {
  let session = expect_call(started(after(1000)), 1000, tick(1000))
  let (session, waiting) = session.send(at(1001), count_event(), b"")
  let (session, actions) = session.answered(at(1010), next(Finished))
  guard actions is [Refuse(ticket, PluginFinished)] else {
    fail("expected a refusal")
  }
  assert_eq(ticket, waiting)
  assert_true(session.end() is Some(Finished))
  assert_eq(session.next_time(), None)
  expect_no_call(session, 5000)
  assert_eq(
    send_error(session, "heartbeat.count"),
    "The plugin finished and accepts no more events",
  )
  // The host continues, and its stop hook finds nothing to do.
  let (session, actions) = session.stop(Completed)
  assert_eq(actions, [])
  expect_no_call(session.wake(at(2000)), 5000)
  assert_true(session.released().0.end() is Some(Finished))
}

///|
test "start can give finished" {
  assert_true(started(Finished).end() is Some(Finished))
}

///|
test "an unknown event fails at the sender with no call" {
  assert_eq(
    send_error(started(Idle), "heartbeat.reset"),
    "The plugin does not accept the event 'heartbeat.reset'",
  )
}

///|
test "a rejected event keeps the planned tick" {
  let (session, ticket) = started(after(1000)).send(
    at(400),
    count_event(),
    b"x",
  )
  let session = expect_call(session, 400, handle(b"x"))
  let (session, actions) = session.answered(
    at(410),
    response(Rejected("bad payload")),
  )
  guard actions is [Refuse(refused, error)] else { fail("expected a refusal") }
  assert_eq(refused, ticket)
  assert_eq(
    error.message(),
    "The plugin rejected the event 'heartbeat.count': bad payload",
  )
  assert_eq(session.next_time(), Some(at(1000)))
  // Also when the tick became due during the rejected call.
  let (session, _) = session.send(at(950), count_event(), b"y")
  let session = expect_call(session, 950, handle(b"y"))
  let (session, _) = session.answered(at(1010), response(Rejected("no")))
  ignore(expect_call(session, 1010, tick(1010)))
}

///|
test "a failure refuses the sender and the waiting senders and gives no call" {
  let (session, a) = started(after(1000)).send(at(10), count_event(), b"A")
  let session = expect_call(session, 10, handle(b"A"))
  let (session, b) = session.send(at(11), count_event(), b"B")
  let (session, actions) = session.answered(at(20), response(Failed("no disk")))
  guard actions
    is [
      Fail(failure),
      Refuse(first, PluginFailed(_)),
      Refuse(second, PluginFailed(_)),
    ] else {
    fail("expected a failure")
  }
  assert_eq((first, second), (a, b))
  assert_eq(failure.message(), "the operation 'handle' failed: no disk")
  assert_eq(
    send_error(session, "heartbeat.count"),
    "The plugin failed: the operation 'handle' failed: no disk",
  )
  expect_no_call(session, 5000)
  let (session, actions) = session.stop(Failed)
  assert_eq(actions, [])
  expect_no_call(session, 5000)
}

///|
test "a lost plugin fails during a call and between two calls" {
  let session = started(Idle)
  let (ended, actions) = session.broken(Lost("exit code 3"))
  guard actions is [Fail(NoResponse(operation=None, ..))] else {
    fail("expected a failure")
  }
  assert_eq(ended.broken(Lost("again")).1, [])
  let (session, _) = session.send(at(1), count_event(), b"")
  let session = expect_call(session, 1, handle(b""))
  let (session, actions) = session.broken(Trapped("unreachable"))
  guard actions
    is [
      Fail(NoResponse(operation=Some(Handle), ..)),
      Refuse(_, PluginFailed(_)),
    ] else {
    fail("expected a failure")
  }
  // A response that comes too late changes nothing.
  assert_eq(session.answered(at(5), handled(Idle, b"")).1, [])
}

///|
test "stop waits for the call in progress and refuses the waiting events" {
  let (session, a) = started(after(1000)).send(at(10), count_event(), b"A")
  let session = expect_call(session, 10, handle(b"A"))
  let (session, b) = session.send(at(11), count_event(), b"B")
  let (session, actions) = session.stop(Signal)
  guard actions is [Refuse(refused, PluginStopped)] else {
    fail("expected a refusal")
  }
  assert_eq(refused, b)
  assert_eq(
    send_error(session, "heartbeat.count"),
    "The plugin stopped and accepts no more events",
  )
  expect_no_call(session, 12)
  assert_eq(session.stop(Failed).1, [])
  let (session, actions) = session.answered(at(20), handled(after(1), b"1"))
  assert_eq(actions, [Answer(a, b"1")])
  assert_eq(session.next_time(), None)
  let session = expect_call(session, 20, Stop(Signal))
  expect_no_call(session, 21)
  let (session, actions) = session.answered(at(30), response(Stopped))
  assert_eq(actions, [])
  assert_true(session.end() is Some(Stopped))
  assert_eq(
    send_error(session, "heartbeat.count"),
    "The plugin stopped and accepts no more events",
  )
}

///|
test "stop follows a rejected event" {
  let (session, _) = started(after(1000)).send(at(10), count_event(), b"A")
  let session = expect_call(session, 10, handle(b"A"))
  let (session, _) = session.stop(Requested)
  let (session, actions) = session.answered(at(20), response(Rejected("no")))
  guard actions is [Refuse(_, _)] else { fail("expected a refusal") }
  ignore(expect_call(session, 20, Stop(Requested)))
}

///|
test "an idle plugin gets stop at once, and a failure of stop is a failure" {
  let (session, actions) = started(after(1000)).stop(Completed)
  assert_eq(actions, [])
  let session = expect_call(session, 5, Stop(Completed))
  let (session, actions) = session.answered(at(6), response(Failed("no flush")))
  guard actions is [Fail(Reported(operation=Stop, message="no flush"))] else {
    fail("expected a failure")
  }
  assert_true(session.end() is Some(Failed(_)))
}

///|
test "a plugin that finishes during a stop request gets no stop call" {
  let (session, _) = started(Idle).send(at(1), count_event(), b"")
  let session = expect_call(session, 1, handle(b""))
  let (session, _) = session.stop(Requested)
  let (session, actions) = session.answered(at(3), handled(Finished, b"1"))
  guard actions is [Answer(_, b"1")] else { fail("expected an answer") }
  assert_true(session.end() is Some(Finished))
  expect_no_call(session, 4)
}

///|
test "a release without stop refuses the sender in progress and the waiting senders" {
  let (session, a) = started(Idle).send(at(1), count_event(), b"A")
  let session = expect_call(session, 1, handle(b"A"))
  let (session, b) = session.send(at(2), count_event(), b"B")
  let (session, actions) = session.released()
  guard actions is [Refuse(first, PluginStopped), Refuse(second, PluginStopped)] else {
    fail("expected two refusals")
  }
  assert_eq((first, second), (a, b))
  assert_true(session.end() is Some(Stopped))
  expect_no_call(session, 3)
}

///|
test "a late call gives a warning and its reply" {
  let (session, ticket) = started(Idle).send(at(0), count_event(), b"")
  // The time starts when the host makes the call, not when the event arrives.
  let session = expect_call(session, 200, handle(b""))
  let (on_time, actions) = session.answered(at(300), handled(Idle, b"1"))
  assert_eq(actions, [Answer(ticket, b"1")])
  assert_true(on_time.end() is None)
  let (late, actions) = session.answered(at(500), handled(Idle, b"1"))
  guard actions is [Warn(call), Answer(_, b"1")] else {
    fail("expected a warning")
  }
  assert_eq(
    (call.operation, call.limit.to_millis(), call.elapsed.to_millis()),
    (Handle, 100, 300),
  )
  assert_true(late.end() is None)
}

///|
test "an enforced limit gives no warning" {
  let (launch, _) = @plugins.Launch::new(
    at(0),
    { ..limit(100), enforcement: Enforced, },
    b"",
  )
  guard launch.answered(at(500), response(Described(description())))
    is Call(_, _, None) else {
    fail("expected no warning")
  }
}
