// The async-test harness of the request scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Concurrent requests: each caller receives only its own reply" {
  request_concurrent_requests_each_caller_receives_only_its_own_reply()
}

///|
async test "Duplicate or late reply: the duplicate reports expired and the actor goes on" {
  request_duplicate_or_late_reply_the_duplicate_reports_expired_and_the_actor_goes_on()
}

///|
async test "Different replies in one protocol: an Int and a String" {
  request_different_replies_in_one_protocol_an_int_and_a_string()
}

///|
async test "Explicit indefinite wait: the ask wakes with closed" {
  request_explicit_indefinite_wait_the_ask_wakes_with_closed()
}

///|
async test "Actor fails before replying: every caller wakes with the cause" {
  request_actor_fails_before_replying_every_caller_wakes_with_the_cause()
}

///|
async test "Cancel a caller: the request changes the state and its reply expires" {
  request_cancel_a_caller_the_request_changes_the_state_and_its_reply_expires()
}

///|
async test "Map an event to a protocol: the event enters the same mailbox" {
  request_map_an_event_to_a_protocol_the_event_enters_the_same_mailbox()
}

///|
async test "Ask a custom destination: the ask returns the typed response" {
  request_ask_a_custom_destination_the_ask_returns_the_typed_response()
}
