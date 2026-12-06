// The async-test harness of the dead_letters scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Dead-letter counter: an actor counts undelivered messages by reason" {
  dead_letters_dead_letter_counter_an_actor_counts_undelivered_messages_by_reason()
}

///|
async test "Logger bridge: an actor writes runtime events to a logger" {
  dead_letters_logger_bridge_an_actor_writes_runtime_events_to_a_logger()
}
