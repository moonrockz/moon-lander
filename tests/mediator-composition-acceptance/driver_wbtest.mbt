// The timeout and topic operations under the virtual-time driver on
// wasm-gc: a handler that waits has the behavior of wasm, js and native
// (spec mediator-async, "Timeout and topic operations wait under a driver
// on wasm-gc").

///|
test "handlers overlap on wasm-gc" {
  let log = []
  let all = @mediator_async.topic((_ : Unit, _ : Entered) => {
    log.push("one start")
    @runtime.sleep(10)
    log.push("one end")
  }).add((_, _) => {
    log.push("two start")
    @runtime.sleep(10)
    log.push("two end")
  })
  let end = @driver.run_virtual(() => {
    all.publish_concurrent((), Entered("Ann"))
    @runtime.now()
  })
  assert_eq(log, ["one start", "two start", "one end", "two end"])
  assert_eq(end, 10L)
}

///|
test "failures in add order on wasm-gc" {
  let all = @mediator_async.topic((_ : Unit, _ : Entered) => {
      @runtime.sleep(10)
      raise Full("one")
    })
    .add((_, _) => ())
    .add((_, _) => {
      @runtime.sleep(5)
      raise Full("three")
    })
  let caught : Ref[Error?] = Ref(None)
  @driver.run_virtual(() => {
    all.publish_concurrent((), Entered("Ann")) catch {
      error => caught.val = Some(error)
    }
  })
  expect_publish_failed(caught.val, handlers=3, failures=[
    (1, "one"),
    (3, "three"),
  ])
}

///|
test "the handler is too slow on wasm-gc" {
  let limit = @lander_core.TimeLimit::millis(50)
  let sender : @mediator_async.Sender[Unit, Int32, Int32] = @mediator_async.sender((
      _,
      request,
    ) => {
      @runtime.sleep(1000)
      request + 1
    },
  ).use_(@mediator_async.timeout(limit))
  let caught : Ref[Error?] = Ref(None)
  let end = @driver.run_virtual(() => {
    let _ = sender.send((), 1) catch {
      error => {
        caught.val = Some(error)
        0
      }
    }
    @runtime.now()
  })
  assert_eq(end, 50L)
  guard caught.val is Some(@mediator.TimedOut(after=actual)) else {
    fail("send did not raise the mediator timeout error")
  }
  assert_eq(actual, limit)
}
