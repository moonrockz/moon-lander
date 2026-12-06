///|
pub async fn topic_fan_out_to_actors_each_actor_gets_one_event_without_waiting_for_handlers() -> Unit {
  let gate : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  let got : @runtime.Queue[String] = @runtime.Queue(kind=Unbounded)
  let events = @actors.scope(scope => {
    let topic : @actors.Topic[Int32] = @actors.Topic::new()
    let slow = scope.start((), (_, event : Int32) => {
      gate.get()
      got.put("slow \{event}")
      Continue(())
    })
    let fast = scope.start((), (_, event : Int32) => {
      got.put("fast \{event}")
      Continue(())
    })
    ignore(scope.subscribe(topic, slow.to_ref().to_subject()))
    ignore(scope.subscribe(topic, fast.to_ref().to_subject()))
    topic.publish(1)
    // The publication returned while the slow handler waits at its gate.
    let first = got.get()
    gate.put(())
    [first, got.get()]
  })
  assert_eq(events, ["fast 1", "slow 1"])
}

///|
pub async fn topic_scope_removes_subscriptions_a_later_publication_excludes_the_subscriber() -> Unit {
  let log = []
  @actors.scope(_ => {
    let topic : @actors.Topic[String] = @actors.Topic::new()
    let note : @actors.Subject[String] = @actors.Subject::new(
      send=event => {
        log.push(event)
        Admitted
      },
      try_send=_ => Accepted,
    )
    @actors.scope(inner => ignore(inner.subscribe(topic, note)))
    topic.publish("after")
    assert_eq(topic.subscriber_count(), 0)
  })
  assert_eq(log, [])
}
