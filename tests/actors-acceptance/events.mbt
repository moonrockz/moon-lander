///|
pub async fn events_wait_for_ended_a_test_observes_the_end_event_instead_of_polling_status() -> Unit {
  let events = @actors.RuntimeEvents::new()
  let probe : @runtime.Queue[@actors.ActorEvent] = @runtime.Queue(
    kind=Unbounded,
  )
  @actors.scope(events~, scope => {
    ignore(events.subscribe(scope, @actors.Subject::from_queue(probe)))
    let worker = scope.start((), (_, message : Int32) => {
      if message == 0 {
        Stop
      } else {
        Continue(())
      }
    })
    ignore(probe.get())
    worker.send(1)
    worker.send(0)
    match probe.get() {
      Ended(address, Completed) => {
        assert_eq(address, worker.address())
        assert_true(worker.status() is Ended(Completed))
      }
      other => fail("expected Ended(Completed), got \{other.to_string()}")
    }
  })
}

///|
pub async fn events_opt_in_channel_two_scopes_share_one_runtimeevents_value() -> Unit {
  let probe : @runtime.Queue[@actors.ActorEvent] = @runtime.Queue(
    kind=Unbounded,
  )
  let events = @actors.RuntimeEvents::new()
  @actors.scope(events~, first => {
    ignore(events.subscribe(first, @actors.Subject::from_queue(probe)))
    let a = first.start((), (_, _ : Int32) => Stop)
    @actors.scope(events~, second => {
      let b = second.start((), (_, _ : Int32) => Stop)
      match probe.get() {
        Started(address) => assert_eq(address, a.address())
        other => fail("expected first Started, got \{other.to_string()}")
      }
      match probe.get() {
        Started(address) => {
          assert_eq(address, b.address())
          assert_true(a.address() != b.address())
        }
        other => fail("expected second Started, got \{other.to_string()}")
      }
      assert_eq(a.try_send(0), Accepted)
      assert_eq(b.try_send(0), Accepted)
      a.join()
      b.join()
    })
  })
}
