// The kernel harness of the runtime event scenarios on wasm-gc (spec
// actor-runtime-events, "Event acceptance matrix").

///|
test "Dead-letter counter: an actor counts undelivered messages by reason" {
  @driver.run_virtual(() => {
    dead_letters_dead_letter_counter_an_actor_counts_undelivered_messages_by_reason()
  })
}

///|
test "Logger bridge: an actor writes runtime events to a logger" {
  @driver.run_virtual(() => {
    dead_letters_logger_bridge_an_actor_writes_runtime_events_to_a_logger()
  })
}

///|
test "Wait for Ended: a test observes the end event instead of polling status" {
  @driver.run_virtual(() => {
    events_wait_for_ended_a_test_observes_the_end_event_instead_of_polling_status()
  })
}

///|
test "Opt-in channel: two scopes share one RuntimeEvents value" {
  @driver.run_virtual(() => {
    events_opt_in_channel_two_scopes_share_one_runtimeevents_value()
  })
}
