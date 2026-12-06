///|
#derive(Debug)
suberror Crash {
  Crash
}

///|
pub async fn lifetime_close_with_work_in_flight_close_gives_b_and_c_a_replies_join_waits_for_cleanup() -> Unit {
  let started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let log = []
  @actors.scope(scope => {
    let actor = scope.start(
      (),
      (_, message : (String, @actors.Reply[String]?)) => {
        let (name, reply) = message
        if name == "A" {
          started.put(())
          gate.get()
        }
        if reply is Some(reply) {
          ignore(reply.send(name))
        }
        Continue(())
      },
      on_stop=() => log.push("cleanup"),
    )
    with_group(group => {
      let a = group.spawn(() => actor.ask(reply => ("A", Some(reply))))
      started.get()
      actor.send(("B", None))
      actor.send(("C", None))
      guard actor.close() is Some(pending) else { fail("no snapshot") }
      assert_eq(pending.messages().map(message => message.0), ["B", "C"])
      assert_eq(actor.try_send(("D", None)), Closed)
      gate.put(())
      assert_eq(a.wait(), "A")
    })
    actor.join()
    log.push("joined")
  })
  assert_eq(log, ["cleanup", "joined"])
}

///|
pub async fn lifetime_repeated_close_one_snapshot_and_one_cleanup() -> Unit {
  let cleanups = Ref(0)
  @actors.scope(scope => {
    let actor = scope.start((), (_, _ : Int32) => Continue(()), on_stop=() => {
      cleanups.val += 1
    })
    let first = actor.close()
    let second = actor.close()
    assert_true(first is Some(_))
    assert_true(second is None)
    actor.join()
  })
  assert_eq(cleanups.val, 1)
}

///|
pub async fn lifetime_drain_processes_admitted_work_then_later_sends_fail_closed() -> Unit {
  let log = []
  @actors.scope(scope => {
    let actor = scope.start((), (_, name : String) => {
      @runtime.pause()
      log.push(name)
      Continue(())
    })
    actor.send("A")
    actor.send("B")
    actor.drain()
    assert_eq(actor.try_send("C"), Closed)
  })
  assert_eq(log, ["A", "B"])
}

///|
pub async fn lifetime_cancel_during_a_wait_queued_work_does_not_run_and_pending_asks_wake() -> Unit {
  let started : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let never : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let log = []
  @actors.scope(scope => {
    let actor = scope.start((), (_, message : (String, @actors.Reply[Int32]?)) => {
      log.push(message.0)
      started.put(())
      never.get()
      Continue(())
    })
    actor.send(("first", None))
    started.get()
    let outcome = with_group(group => {
      let waiting = group.spawn(() => {
        try {
          ignore(actor.ask(reply => ("queued", Some(reply))))
          "answered"
        } catch {
          @actors.Closed(_) => "closed"
          _ => "other"
        }
      })
      while actor.queued_count() == 0 {
        @runtime.pause()
      }
      actor.cancel()
      waiting.wait()
    })
    assert_eq(outcome, "closed")
    assert_true(actor.status() is Ended(Cancelled))
  })
  assert_eq(log, ["first"])
}

///|
pub async fn lifetime_idle_actor_on_normal_scope_exit_the_scope_returns_after_its_cleanup() -> Unit {
  let log = []
  @actors.scope(scope => {
    ignore(
      scope.start((), (_, _ : Int32) => Continue(()), on_stop=() => {
        log.push("cleanup")
      }),
    )
  })
  log.push("returned")
  assert_eq(log, ["cleanup", "returned"])
}

///|
pub async fn lifetime_parent_completes_normally_its_child_ends_before_the_parent_join() -> Unit {
  let log = []
  @actors.scope(scope => {
    let parent = scope.spawn((context : @actors.ActorContext[Int32]) => {
      ignore(
        context
        .scope()
        .start((), (_, _ : Int32) => Continue(()), on_stop=() => {
          log.push("child cleanup")
        }),
      )
      @actors.done(1)
    })
    assert_eq(parent.join(), 1)
    log.push("parent joined")
  })
  assert_eq(log, ["child cleanup", "parent joined"])
}

///|
pub async fn lifetime_failure_cancels_siblings_the_scope_reports_the_error_after_cleanup() -> Unit {
  let log = []
  let outcome = try {
    @actors.scope(scope => {
      ignore(
        scope.start((), (_, _ : Int32) => Continue(()), on_stop=() => {
          log.push("sibling cleanup")
        }),
      )
      let failing = scope.start((), (_, _ : Int32) => raise Crash)
      failing.send(1)
      failing.join()
    })
    "returned"
  } catch {
    Crash => "crash"
    _ => "other"
  }
  assert_eq((outcome, log), ("crash", ["sibling cleanup"]))
}

///|
pub async fn lifetime_recovered_receive_the_scope_stays_live_and_another_message_is_processed() -> Unit {
  let result = @actors.scope(scope => {
    let actor = scope.spawn(_ => {
      let failing : @actors.Receive[Int32, Int32] = @actors.receive().bind(_ => {
        raise Crash
      })
      failing.recover(_ => @actors.receive())
    })
    actor.send(1)
    actor.send(2)
    actor.join()
  })
  assert_eq(result, 2)
}

///|
pub async fn lifetime_escaped_scope_handle_a_later_start_gets_a_typed_closed_scope_error() -> Unit {
  let saved = @actors.scope(scope => scope)
  let outcome = try {
    ignore(saved.start((), (_, _ : Int32) => Continue(())))
    "started"
  } catch {
    @actors.ScopeClosed => "scope closed"
    _ => "other"
  }
  assert_eq(outcome, "scope closed")
}

///|
pub async fn lifetime_initialization_failure_the_cause_is_reported_and_the_resource_is_released_once() -> Unit {
  let released = Ref(0)
  @actors.scope(scope => {
    let outcome = try {
      let _ : @actors.Actor[Int32, Unit] = scope.start_with(
        setup => {
          setup.on_stop(() => released.val += 1)
          raise Crash
        },
        (state : Int32, _) => Continue(state),
      )
      "started"
    } catch {
      Crash => "crash"
      _ => "other"
    }
    assert_eq(outcome, "crash")
  })
  assert_eq(released.val, 1)
}

///|
pub async fn lifetime_cleanup_exceeds_its_budget_the_scope_reports_a_typed_cleanup_timeout() -> Unit {
  let limit = @lander_core.TimeLimit::millis(10)
  let outcome = try {
    @actors.scope(scope => {
      ignore(
        scope.start(
          (),
          (_, _ : Int32) => Continue(()),
          on_stop=() => @runtime.sleep(10000),
          cleanup_limit=limit,
        ),
      )
    })
    "returned"
  } catch {
    @actors.CleanupTimedOut(primary=None, ..) => "cleanup timed out"
    _ => "other"
  }
  assert_eq(outcome, "cleanup timed out")
}

///|
pub async fn lifetime_independent_joiners_a_cancelled_joiner_does_not_stop_the_other() -> Unit {
  let result = @actors.scope(scope => {
    let actor = scope.spawn(_ => @actors.receive())
    with_group(group => {
      let cancelled = group.spawn(() => actor.join())
      let kept = group.spawn(() => actor.join())
      @runtime.pause()
      cancelled.cancel()
      actor.send("result")
      kept.wait()
    })
  })
  assert_eq(result, "result")
}
