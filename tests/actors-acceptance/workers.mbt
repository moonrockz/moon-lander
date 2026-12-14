///|
pub async fn worker_routes() -> Unit {
  @actors.scope(scope => {
    let first = scope.start(
      0,
      counter(),
      mailbox=Bounded(@actors.MailboxCapacity::from_int(1)),
    )
    let second = scope.start(10, counter())
    let members = [first.to_ref(), second.to_ref()]
    let router = @workers.Router(ReadOnlyArray::from_array(members))
    assert_eq(router.ask(reply => Read(reply)), 0)
    assert_eq(router.ask(reply => Read(reply)), 10)
    router.send(Increment)
    assert_eq(first.ask(reply => Read(reply)), 1)
    let keyed = @workers.Router(
      ReadOnlyArray::from_array(members),
      routing=Keyed(_ => 0UL),
    )
    assert_eq(keyed.try_send(Increment), Accepted)
    assert_eq(keyed.try_send(Increment), Full)
    assert_eq(keyed.ask(reply => Read(reply)), 2)
    first.drain()
    assert_eq(keyed.try_send(Increment), Closed)
    assert_true(
      (Ok(keyed.ask(reply => Read(reply), timeout=UntilStopped)) catch {
        error => Err(error)
      })
      is Err(@actors.Closed(_)),
    )
    assert_eq(second.ask(reply => Read(reply)), 10)
  })
}

///|
pub async fn worker_sessions() -> Unit {
  @runtime.with_task_group(group => {
    let started = []
    let dispatched = []
    let closed = []
    let pool : @workers.WorkerPool[Int32, Int32] = @workers.WorkerPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      size=@workers.PoolSize(2),
      driver=slot => {
        let index = slot.to_int()
        started.push(index)
        let exited = Ref(false)
        let done = @runtime.Cond()
        let finish = fn() {
          closed.push(index)
          exited.val = true
          done.broadcast()
        }
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, n) => {
              dispatched.push(index)
              if n < 0 {
                Err("session failed")
              } else {
                Ok(n * 2)
              }
            },
            close=finish,
            kill=finish,
            wait_exit=() => {
              while !exited.val {
                done.wait()
              }
              0
            },
          ),
        )
      },
    )
    assert_true(started.is_empty())
    assert_eq(pool.call(Interactive, 21), 42)
    assert_eq(pool.call(Batch, 3), 6)
    assert_true(
      (Ok(pool.call(Batch, -1)) catch { error => Err(error) })
      is Err(WorkerFailed("session failed")),
    )
    assert_eq(pool.call(Batch, 5), 10)
    assert_eq(started, [0, 1])
    assert_eq(dispatched, [0, 1, 0, 1])
    pool.shutdown()
    pool.shutdown()
    assert_eq(closed, [0, 1])
    assert_true(
      (Ok(pool.call(Batch, 7)) catch { error => Err(error) }) is Err(Stopping),
    )
  })
}

///|
/// A blocked session must not prevent another slot from replying. Its
/// deadline kills only that session. Use a condition to acknowledge entry.
pub async fn worker_deadline() -> Unit {
  @runtime.with_task_group(group => {
    let changed = @runtime.Cond()
    let active = Ref(false)
    let killed = []
    let closed = []
    let started = []
    let pool : @workers.WorkerPool[Int32, Int32] = @workers.WorkerPool::start(
      launch=task => group.spawn_bg(task, no_wait=true),
      size=@workers.PoolSize(2),
      routing=Keyed(n => n.to_uint64()),
      spec=@workers.WorkerSpec(call_timeout=@lander_core.TimeLimit::millis(50)),
      driver=slot => {
        let index = slot.to_int()
        started.push(index)
        let exited = Ref(false)
        let finish = fn() {
          exited.val = true
          changed.broadcast()
        }
        Ok(
          @workers.Session(
            initialize=() => Ok(()),
            invoke=(_, n) => {
              if n == 2 {
                active.val = true
                changed.broadcast()
                while !exited.val {
                  changed.wait()
                }
              }
              Ok(index)
            },
            close=() => {
              closed.push(index)
              finish()
            },
            kill=() => {
              killed.push(index)
              finish()
            },
            wait_exit=() => {
              while !exited.val {
                changed.wait()
              }
              0
            },
          ),
        )
      },
    )
    let blocked = group.spawn(() => {
      Ok(pool.call(Batch, 2)) catch {
        error => Err(error)
      }
    })
    while !active.val {
      changed.wait()
    }
    assert_eq(pool.call(Interactive, 3), 1)
    assert_true(blocked.wait() is Err(TimedOut(_)))
    assert_eq(killed, [0])
    assert_eq(pool.call(Interactive, 5), 1)
    pool.shutdown()
    assert_eq(started, [0, 1])
    assert_eq(closed, [1])
  })
}
