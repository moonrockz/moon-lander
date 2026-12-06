// The async-test harness of the service scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Heterogeneous return types: an Int and a String from one service" {
  service_heterogeneous_return_types_an_int_and_a_string_from_one_service()
}

///|
async test "Ask error permits later calls: the next call sees the change" {
  service_ask_error_permits_later_calls_the_next_call_sees_the_change()
}

///|
async test "Tell failure reaches owner: the service ends, cleans up and fails the scope" {
  service_tell_failure_reaches_owner_the_service_ends_cleans_up_and_fails_the_scope()
}

///|
async test "Close a service with queued calls: the queued caller wakes with closed" {
  service_close_a_service_with_queued_calls_the_queued_caller_wakes_with_closed()
}

///|
async test "No explicit reply plumbing: a doubling responder answers 42" {
  service_no_explicit_reply_plumbing_a_doubling_responder_answers_42()
}

///|
async test "Expected rejection: an error value goes to the caller and the next request works" {
  service_expected_rejection_an_error_value_goes_to_the_caller_and_the_next_request_works()
}
