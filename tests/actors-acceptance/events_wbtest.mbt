// The async-test harness of the events scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Wait for Ended: a test observes the end event instead of polling status" {
  events_wait_for_ended_a_test_observes_the_end_event_instead_of_polling_status()
}

///|
async test "Opt-in channel: two scopes share one RuntimeEvents value" {
  events_opt_in_channel_two_scopes_share_one_runtimeevents_value()
}
