///|
fn MessagingWorld::immediate(self : MessagingWorld) -> Unit raise {
  let topic : @mediator.Topic[Unit, String] = @mediator.topic((_, event) => {
      self.deliveries.push(1)
      raise @mediator.MediatorError::rejected(event)
    })
    .add((_, _) => self.deliveries.push(2))
    .add((_, _) => {
      self.deliveries.push(3)
      raise @mediator.MediatorError::rejected("private-cause")
    })
    .use_(
      @mediator.middleware((next, ctx, event) => {
        next(ctx, event) catch {
          @mediator.PublishFailed(_) as error => {
            self.calls += 1
            self.record_failure(error)
            assert_eq(
              error.message(),
              "Publish failed: 2 of 3 handlers raised an error (positions 1, 3)",
            )
          }
          other => raise other
        }
      }),
    )
  topic.publish((), "private-event")
}

///|
async fn MessagingWorld::local_limit(self : MessagingWorld, ms : Int32) -> Unit {
  let slow : @mediator_async.Sender[Unit, Unit, Unit] = @mediator_async.sender((
    _,
    _,
  ) => {
    self.deliveries.push(1)
    @runtime.Cond().wait()
  }).use_(@mediator_async.timeout(@lander.TimeLimit::millis(ms)))
  let topic : @mediator_async.Topic[Unit, Unit] = @mediator_async.topic((
    ctx,
    ev,
  ) => slow.send(ctx, ev)).add((_, _) => self.deliveries.push(2))
  try topic.publish((), ()) catch {
    @mediator.PublishFailed(handlers~, failures~) => {
      assert_eq(handlers, 2)
      assert_eq(failures.length(), 1)
      guard failures.get(0) is Some(failure) else { fail("missing failure") }
      guard failure.error is @mediator.TimedOut(after~) else {
        fail("expected subscriber timeout")
      }
      self.failures = [failure.position]
      self.expiry = Some(after.to_millis())
    }
    error => raise error
  } noraise {
    _ => fail("missing aggregate")
  }
}

///|
priv enum DispatchExit {
  Deadline(Int32)
  CancelSend
  CancelPublish
}

///|
async fn MessagingWorld::dispatch_exit(
  self : MessagingWorld,
  exit : DispatchExit,
) -> Unit {
  let entered : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  async fn block(_ctx : Unit, _input : Unit) -> Unit {
    self.trace.push("entered")
    defer self.trace.push("stopped")
    entered.put(())
    @runtime.Cond().wait()
  }
  let cleanup : @mediator_async.Middleware[Unit, Unit, Unit] = @mediator_async.finally_((
      _,
      _,
    ) => self.trace.push("finally"),
  )
  let success : @mediator_async.Middleware[Unit, Unit, Unit] = @mediator_async.after((
      _,
      _,
      _,
    ) => self.trace.push("success"),
  )
  let sender = @mediator_async.sender(block).use_(cleanup).use_(success)
  match exit {
    Deadline(ms) => {
      let limit = @lander.TimeLimit::millis(ms)
      try sender.use_(@mediator_async.timeout(limit)).send((), ()) catch {
        @mediator.TimedOut(after~) => self.expiry = Some(after.to_millis())
        error => raise error
      } noraise {
        _ => fail("expected call deadline")
      }
    }
    CancelSend | CancelPublish =>
      @runtime.with_task_group(group => {
        let task = group.spawn(() => {
          if exit is CancelSend {
            sender.send((), ())
          } else {
            let topic : @mediator_async.Topic[Unit, Unit] = @mediator_async.topic((
                  _,
                  _,
                ) => {
                  self.trace.push("failed")
                  raise @mediator.MediatorError::rejected("first")
                },
              )
              .add(block)
              .add((_, _) => self.trace.push("third"))
              .use_(cleanup)
              .use_(success)
            topic.publish((), ())
          }
        })
        entered.get()
        task.cancel()
        try task.wait() catch {
          @runtime.WaitedTaskAlreadyCancelled => ()
          error => raise error
        } noraise {
          _ => fail("expected cancellation")
        }
      })
  }
}
