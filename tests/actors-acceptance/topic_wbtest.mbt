// The async-test harness of the topic scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Fan-out to actors: each actor gets one event without waiting for handlers" {
  topic_fan_out_to_actors_each_actor_gets_one_event_without_waiting_for_handlers()
}

///|
async test "Scope removes subscriptions: a later publication excludes the subscriber" {
  topic_scope_removes_subscriptions_a_later_publication_excludes_the_subscriber()
}
