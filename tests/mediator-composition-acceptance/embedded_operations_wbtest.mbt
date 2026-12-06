///|
struct Entered(String)

///|
suberror JoinError {
  Full(String)
}

///|
/// A handler that does not wait: it checks the event, records its start and
/// its end, and raises `Full(name)` when `fails` is true.
fn step(
  log : Array[String],
  name : String,
  fails~ : Bool = false,
) -> async (Unit, Entered) -> Unit {
  (_, ev) => {
    let Entered(person) = ev
    assert_eq(person, "Ann")
    log.push(name + " start")
    log.push(name + " end")
    if fails {
      raise Full(name)
    }
  }
}

///|
/// Run `command` with `services` in the embedded host, and give the outcome.
fn[S] run_embedded_with(
  name : String,
  services : S,
  command : async (S) -> Unit,
) -> @hosting.RunOutcome raise {
  let host = @hosting.builder(@lander_core.AppName::parse(name), [])
    |> @hosting.error_report((_, _) => ())
    |> @hosting.build(_ => services)
  @hosting.run_embedded(host, ctx => command(ctx.services))
}

///|
/// Check that `error` is one `PublishFailed` for `handlers` handlers whose
/// failures are `Full` errors with the given positions and names.
fn expect_publish_failed(
  error : Error?,
  handlers~ : Int32,
  failures~ : Array[(Int32, String)],
) -> Unit raise {
  guard error is Some(@mediator.PublishFailed(handlers=count, failures=got)) else {
    fail("publish did not raise one PublishFailed")
  }
  assert_eq(count, handlers)
  let seen = got
    .to_array()
    .map(failure => {
      guard failure.error is Full(name) else {
        fail("a failure holds another error: \{failure.error}")
      }
      (failure.position, name)
    })
  assert_eq(seen, failures)
}

///|
test "an embedded publish runs the handlers one at a time in add order" {
  let log = []
  let all = @mediator_async.topic(step(log, "one"))
    .add(step(log, "two"))
    .add(step(log, "three"))
  let outcome = run_embedded_with("embedded-publish", all, topic => {
    topic.publish((), Entered("Ann"))
    log.push("command returned")
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_true(outcome.stop_reason() is Completed)
  assert_eq(log, [
    "one start", "one end", "two start", "two end", "three start", "three end", "command returned",
  ])
}

///|
test "an embedded publish runs every handler after the second of three raises" {
  let log = []
  let all = @mediator_async.topic(step(log, "one"))
    .add(step(log, "two", fails=true))
    .add(step(log, "three"))
  let caught : Ref[Error?] = Ref(None)
  let outcome = run_embedded_with("embedded-publish-failure", all, topic => {
    topic.publish((), Entered("Ann")) catch {
      error => caught.val = Some(error)
    }
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  expect_publish_failed(caught.val, handlers=3, failures=[(2, "two")])
  assert_eq(log, [
    "one start", "one end", "two start", "two end", "three start", "three end",
  ])
}

///|
test "an embedded concurrent publish runs every handler in add order" {
  let log = []
  let all = @mediator_async.topic(step(log, "one"))
    .add(step(log, "two"))
    .add(step(log, "three"))
  let outcome = run_embedded_with("embedded-concurrent", all, topic => {
    topic.publish_concurrent((), Entered("Ann"))
    log.push("command returned")
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_true(outcome.stop_reason() is Completed)
  assert_eq(log, [
    "one start", "one end", "two start", "two end", "three start", "three end", "command returned",
  ])
}

///|
test "an embedded concurrent publish reports the failures in add order" {
  let log = []
  let all = @mediator_async.topic(step(log, "one", fails=true))
    .add(step(log, "two"))
    .add(step(log, "three", fails=true))
  let caught : Ref[Error?] = Ref(None)
  let outcome = run_embedded_with("embedded-concurrent-failure", all, topic => {
    topic.publish_concurrent((), Entered("Ann")) catch {
      error => caught.val = Some(error)
    }
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  expect_publish_failed(caught.val, handlers=3, failures=[
    (1, "one"),
    (3, "three"),
  ])
  assert_eq(log, [
    "one start", "one end", "two start", "two end", "three start", "three end",
  ])
}

///|
test "an embedded publish failure is the failure of the command" {
  let log = []
  let all = @mediator_async.topic(step(log, "one", fails=true))
  let outcome = run_embedded_with("embedded-publish-command", all, topic => {
    topic.publish_concurrent((), Entered("Ann"))
  })
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(
    outcome.stop_reason()
    is Failed(@mediator.PublishFailed(handlers=1, failures=_)),
  )
}

///|
test "topic middleware encloses each embedded publish" {
  let log = []
  let all = @mediator_async.topic(step(log, "one"))
    .add(step(log, "two"))
    .use_(@mediator_async.finally_((_, _) => log.push("finally")))
    .use_(@mediator_async.before((_, _) => log.push("before")))
    .use_(@mediator_async.after((_, _, _) => log.push("after")))
  let outcome = run_embedded_with("embedded-topic-middleware", all, topic => {
    topic.publish((), Entered("Ann"))
    topic.publish_concurrent((), Entered("Ann"))
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  let once = [
    "before", "one start", "one end", "two start", "two end", "after", "finally",
  ]
  assert_eq(log, [..once, ..once])
}

///|
test "a wrapped core topic publishes in the embedded host" {
  let log = []
  let core : @mediator.Topic[Unit, Entered] = @mediator.topic((_, _) => {
    log.push("core")
    raise Full("core")
  })
  let wrapped = @mediator_async.Topic::from_sync(core)
  let added = wrapped.add(step(log, "own"))
  let core_error : Ref[Error?] = Ref(None)
  let combined : Ref[Error?] = Ref(None)
  let outcome = run_embedded_with("embedded-core-topic", (wrapped, added), topics => {
    topics.0.publish_concurrent((), Entered("Ann")) catch {
      error => core_error.val = Some(error)
    }
    topics.1.publish_concurrent((), Entered("Ann")) catch {
      error => combined.val = Some(error)
    }
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  // The wrapped topic passes the core error out unchanged.
  expect_publish_failed(core_error.val, handlers=1, failures=[(1, "core")])
  // After `add`, the core publish is the handler at position 1.
  guard combined.val
    is Some(@mediator.PublishFailed(handlers=2, failures=nested)) else {
    fail("the combined publish did not raise one PublishFailed")
  }
  guard nested.to_array() is [failure] else {
    fail("the combined publish did not report one failure")
  }
  assert_eq(failure.position, 1)
  expect_publish_failed(Some(failure.error), handlers=1, failures=[(1, "core")])
  assert_eq(log, ["core", "core", "own start", "own end"])
}

///|
test "an embedded timeout gives the reply of a step that does not wait" {
  let log = []
  let sender : @mediator_async.Sender[Unit, Int32, Int32] = @mediator_async.sender((
        _,
        request,
      ) => {
        log.push("handler")
        request + 1
      },
    )
    .use_(@mediator_async.finally_((_, _) => log.push("finally")))
    .use_(@mediator_async.timeout(@lander_core.TimeLimit::millis(1)))
  let reply : Ref[Int32?] = Ref(None)
  let outcome = run_embedded_with("embedded-timeout", sender, sender => {
    reply.val = Some(sender.send((), 41))
  })
  assert_eq(outcome.exit_code().to_int(), 0)
  assert_eq(reply.val, Some(42))
  assert_eq(log, ["handler", "finally"])
}

///|
test "an embedded timeout passes the error of its step out unchanged" {
  let sender : @mediator_async.Sender[Unit, Int32, Int32] = @mediator_async.sender((
      _,
      _,
    ) => raise Full("handler"),
  ).use_(@mediator_async.timeout(@lander_core.TimeLimit::millis(1)))
  let outcome = run_embedded_with("embedded-timeout-failure", sender, sender => {
    ignore(sender.send((), 1))
  })
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(outcome.stop_reason() is Failed(Full("handler")))
}

///|
test "a handler that waits in an embedded concurrent publish stays a typed failure" {
  let log = []
  let held : Array[() -> Unit] = []
  let all = @mediator_async.topic((_ : Unit, _ : Entered) => {
      log.push("one start")
      suspend_here(wake => held.push(() => wake(())))
      log.push("one end")
    })
    .add(step(log, "two"))
    .use_(@mediator_async.timeout(@lander_core.TimeLimit::millis(1)))
  let outcome = run_embedded_with("embedded-publish-suspension", all, topic => {
    topic.publish_concurrent((), Entered("Ann"))
  })
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(outcome.failures() is [@hosting.CommandSuspended])
  // The publish runs the ready tasks before its caller suspends, so the
  // second handler runs to its end while the first one waits.
  assert_eq(log, ["one start", "two start", "two end"])
  assert_eq(held.length(), 1)
  held[0]()
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(outcome.failures() is [@hosting.CommandSuspended])
}
