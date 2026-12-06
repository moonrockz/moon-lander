// The async-test harness of the counter scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Counter with default settings: the reply is one" {
  counter_counter_with_default_settings_the_reply_is_one()
}

///|
async test "Concurrent producers: the second handler starts after the first ends" {
  counter_concurrent_producers_the_second_handler_starts_after_the_first_ends()
}

///|
async test "Independent actors: one actor waits while another processes" {
  counter_independent_actors_one_actor_waits_while_another_processes()
}

///|
async test "Finite actor: join gives the total and the actor accepts no more" {
  counter_finite_actor_join_gives_the_total_and_the_actor_accepts_no_more()
}
