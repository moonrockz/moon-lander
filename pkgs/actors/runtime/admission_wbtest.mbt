///|
async test "ADM-1: a producer cancelled while it waits for space leaves no waiter and no message" {
  let started : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let gate : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let producing : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let log = []
  scope(scope => {
    let one = @policy.MailboxCapacity::from_int(1)
    let worker = scope.start((), mailbox=Bounded(one), (_, value : Int32) => {
      if value == 0 {
        started.put(())
        gate.get()
      } else {
        log.push(value)
      }
      Continue(())
    })
    worker.send(0)
    started.get()
    worker.send(1)
    let mailbox = worker.target.mailbox
    @aio.with_task_group(group => {
      let producer = group.spawn(() => {
        producing.put(())
        worker.send(2)
      })
      producing.get()
      // The producer acknowledged just before its send; wait until it waits.
      while mailbox.waiting_producers == 0 {
        @aio.pause()
      }
      assert_eq(mailbox.waiting_producers, 1)
      assert_eq(worker.queued_count(), 1)
      producer.cancel()
    })
    assert_eq(mailbox.waiting_producers, 0)
    assert_eq(worker.queued_count(), 1)
    gate.put(())
    worker.send(3)
    while log.length() < 2 {
      @aio.pause()
    }
  })
  // Message 2 never entered the mailbox.
  assert_eq(log, [1, 3])
}

///|
async test "ADM-1: blocked producers wake on close and leave no waiter" {
  let started : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let gate : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let outcomes = []
  scope(scope => {
    let one = @policy.MailboxCapacity::from_int(1)
    let worker = scope.start((), mailbox=Bounded(one), (_, value : Int32) => {
      if value == 0 {
        started.put(())
        gate.get()
        Stop
      } else {
        Continue(())
      }
    })
    worker.send(0)
    started.get()
    worker.send(1)
    let mailbox = worker.target.mailbox
    @aio.with_task_group(group => {
      for value in 2..<4 {
        group.spawn_bg(() => {
          let outcome = try {
            worker.send(value)
            "admitted"
          } catch {
            Closed(_) => "closed"
            _ => "other"
          }
          outcomes.push(outcome)
        })
      }
      while mailbox.waiting_producers < 2 {
        @aio.pause()
      }
      gate.put(())
    })
    assert_eq(mailbox.waiting_producers, 0)
  })
  assert_eq(outcomes, ["closed", "closed"])
}

///|
async test "ADM-1: a producer that is cancelled in the round of its wake admits nothing" {
  let gate : @aio.Queue[Unit] = @aio.Queue(kind=Unbounded)
  let log = []
  scope(scope => {
    let one = @policy.MailboxCapacity::from_int(1)
    let cancel : Ref[() -> Unit] = Ref(() => ())
    let worker = scope.start((), mailbox=Bounded(one), (_, value : Int32) => {
      log.push(value)
      if value == 0 {
        gate.get()
      } else {
        // Taking message 1 woke the producer of message 2, which has not run.
        (cancel.val)()
      }
      Continue(())
    })
    worker.send(0)
    while log.is_empty() {
      @aio.pause()
    }
    worker.send(1)
    cancel.val = (scope.spawn_task)(() => worker.send(2))
    let mailbox = worker.target.mailbox
    while mailbox.waiting_producers == 0 {
      @aio.pause()
    }
    gate.put(())
    while mailbox.waiting_producers > 0 || worker.queued_count() > 0 {
      @aio.pause()
    }
    worker.send(3)
    worker.drain()
  })
  assert_eq(log, [0, 1, 3])
}
