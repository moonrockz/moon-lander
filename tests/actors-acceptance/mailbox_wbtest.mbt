// The async-test harness of the mailbox scenarios. It runs on the
// event loop of `moonbitlang/core/async`; the kernel harness runs the same
// scenarios on wasm-gc.

///|
async test "Receive order: three receives give A, B and C" {
  mailbox_receive_order_three_receives_give_a_b_and_c()
}

///|
async test "Timeout preserves the mailbox: a later message is the next receive" {
  mailbox_timeout_preserves_the_mailbox_a_later_message_is_the_next_receive()
}

///|
async test "Poll after close: a poll on a closed empty mailbox continues as closed" {
  mailbox_poll_after_close_a_poll_on_a_closed_empty_mailbox_continues_as_closed()
}

///|
async test "Skip an earlier message: select B, then receive A and C" {
  mailbox_skip_an_earlier_message_select_b_then_receive_a_and_c()
}

///|
async test "Non-matches still occupy capacity, and a timed select keeps them" {
  mailbox_non_matches_still_occupy_capacity_and_a_timed_select_keeps_them()
}

///|
async test "Full mailbox: the producer waits until the actor takes the queued message" {
  mailbox_full_mailbox_the_producer_waits_until_the_actor_takes_the_queued_message()
}

///|
async test "Unbounded opt-in: more than 128 messages without a wait" {
  mailbox_unbounded_opt_in_more_than_128_messages_without_a_wait()
}

///|
async test "Reenqueue keeps FIFO order: B then C" {
  mailbox_reenqueue_keeps_fifo_order_b_then_c()
}

///|
async test "Unit test of a protocol: the test runner keeps the noise in order" {
  mailbox_unit_test_of_a_protocol_the_test_runner_keeps_the_noise_in_order()
}
