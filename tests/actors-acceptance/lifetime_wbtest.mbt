// The async-test harness of the lifetime scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Close with work in flight: close gives B and C, A replies, join waits for cleanup" {
  lifetime_close_with_work_in_flight_close_gives_b_and_c_a_replies_join_waits_for_cleanup()
}

///|
async test "Repeated close: one snapshot and one cleanup" {
  lifetime_repeated_close_one_snapshot_and_one_cleanup()
}

///|
async test "Drain processes admitted work, then later sends fail closed" {
  lifetime_drain_processes_admitted_work_then_later_sends_fail_closed()
}

///|
async test "Cancel during a wait: queued work does not run and pending asks wake" {
  lifetime_cancel_during_a_wait_queued_work_does_not_run_and_pending_asks_wake()
}

///|
async test "Idle actor on normal scope exit: the scope returns after its cleanup" {
  lifetime_idle_actor_on_normal_scope_exit_the_scope_returns_after_its_cleanup()
}

///|
async test "Parent completes normally: its child ends before the parent join" {
  lifetime_parent_completes_normally_its_child_ends_before_the_parent_join()
}

///|
async test "Failure cancels siblings: the scope reports the error after cleanup" {
  lifetime_failure_cancels_siblings_the_scope_reports_the_error_after_cleanup()
}

///|
async test "Recovered receive: the scope stays live and another message is processed" {
  lifetime_recovered_receive_the_scope_stays_live_and_another_message_is_processed()
}

///|
async test "Escaped scope handle: a later start gets a typed closed-scope error" {
  lifetime_escaped_scope_handle_a_later_start_gets_a_typed_closed_scope_error()
}

///|
async test "Initialization failure: the cause is reported and the resource is released once" {
  lifetime_initialization_failure_the_cause_is_reported_and_the_resource_is_released_once()
}

///|
async test "Cleanup exceeds its budget: the scope reports a typed cleanup timeout" {
  lifetime_cleanup_exceeds_its_budget_the_scope_reports_a_typed_cleanup_timeout()
}

///|
async test "Independent joiners: a cancelled joiner does not stop the other" {
  lifetime_independent_joiners_a_cancelled_joiner_does_not_stop_the_other()
}
