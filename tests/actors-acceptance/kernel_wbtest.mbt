// The kernel harness: each scenario runs as a sync test under the
// virtual-time driver on wasm-gc (spec actors, "Runtime acceptance matrix").

///|
test "Counter with default settings: the reply is one" {
  @driver.run_virtual(() => {
    counter_counter_with_default_settings_the_reply_is_one()
  })
}

///|
test "Concurrent producers: the second handler starts after the first ends" {
  @driver.run_virtual(() => {
    counter_concurrent_producers_the_second_handler_starts_after_the_first_ends()
  })
}

///|
test "Independent actors: one actor waits while another processes" {
  @driver.run_virtual(() => {
    counter_independent_actors_one_actor_waits_while_another_processes()
  })
}

///|
test "Finite actor: join gives the total and the actor accepts no more" {
  @driver.run_virtual(() => {
    counter_finite_actor_join_gives_the_total_and_the_actor_accepts_no_more()
  })
}

///|
test "Discover a named actor: lookup gives a counter reference" {
  @driver.run_virtual(() => {
    directory_discover_a_named_actor_lookup_gives_a_counter_reference()
  })
}

///|
test "Valid names and boundaries, and invalid names with their rule" {
  @driver.run_virtual(() => {
    directory_valid_names_and_boundaries_and_invalid_names_with_their_rule()
  })
}

///|
test "Same name in separate directories: each lookup finds its own actor" {
  @driver.run_virtual(() => {
    directory_same_name_in_separate_directories_each_lookup_finds_its_own_actor()
  })
}

///|
test "Replacement with the same name: old directories keep the old actor" {
  @driver.run_virtual(() => {
    directory_replacement_with_the_same_name_old_directories_keep_the_old_actor()
  })
}

///|
test "Preserve an earlier directory: add and remove give new values" {
  @driver.run_virtual(() => {
    directory_preserve_an_earlier_directory_add_and_remove_give_new_values()
  })
}

///|
test "Directory difference: A minus B, A minus empty and A minus A" {
  @driver.run_virtual(() => {
    directory_directory_difference_a_minus_b_a_minus_empty_and_a_minus_a()
  })
}

///|
test "Compose across owner scopes: scope A ends, B's actor stays, the directory keeps both" {
  @driver.run_virtual(() => {
    directory_compose_across_owner_scopes_scope_a_ends_b_s_actor_stays_the_directory_keeps_both()
  })
}

///|
test "Close with work in flight: close gives B and C, A replies, join waits for cleanup" {
  @driver.run_virtual(() => {
    lifetime_close_with_work_in_flight_close_gives_b_and_c_a_replies_join_waits_for_cleanup()
  })
}

///|
test "Repeated close: one snapshot and one cleanup" {
  @driver.run_virtual(() => {
    lifetime_repeated_close_one_snapshot_and_one_cleanup()
  })
}

///|
test "Drain processes admitted work, then later sends fail closed" {
  @driver.run_virtual(() => {
    lifetime_drain_processes_admitted_work_then_later_sends_fail_closed()
  })
}

///|
test "Cancel during a wait: queued work does not run and pending asks wake" {
  @driver.run_virtual(() => {
    lifetime_cancel_during_a_wait_queued_work_does_not_run_and_pending_asks_wake()
  })
}

///|
test "Idle actor on normal scope exit: the scope returns after its cleanup" {
  @driver.run_virtual(() => {
    lifetime_idle_actor_on_normal_scope_exit_the_scope_returns_after_its_cleanup()
  })
}

///|
test "Parent completes normally: its child ends before the parent join" {
  @driver.run_virtual(() => {
    lifetime_parent_completes_normally_its_child_ends_before_the_parent_join()
  })
}

///|
test "Failure cancels siblings: the scope reports the error after cleanup" {
  @driver.run_virtual(() => {
    lifetime_failure_cancels_siblings_the_scope_reports_the_error_after_cleanup()
  })
}

///|
test "Recovered receive: the scope stays live and another message is processed" {
  @driver.run_virtual(() => {
    lifetime_recovered_receive_the_scope_stays_live_and_another_message_is_processed()
  })
}

///|
test "Escaped scope handle: a later start gets a typed closed-scope error" {
  @driver.run_virtual(() => {
    lifetime_escaped_scope_handle_a_later_start_gets_a_typed_closed_scope_error()
  })
}

///|
test "Initialization failure: the cause is reported and the resource is released once" {
  @driver.run_virtual(() => {
    lifetime_initialization_failure_the_cause_is_reported_and_the_resource_is_released_once()
  })
}

///|
test "Cleanup exceeds its budget: the scope reports a typed cleanup timeout" {
  @driver.run_virtual(() => {
    lifetime_cleanup_exceeds_its_budget_the_scope_reports_a_typed_cleanup_timeout()
  })
}

///|
test "Independent joiners: a cancelled joiner does not stop the other" {
  @driver.run_virtual(() => {
    lifetime_independent_joiners_a_cancelled_joiner_does_not_stop_the_other()
  })
}

///|
test "Receive order: three receives give A, B and C" {
  @driver.run_virtual(() => {
    mailbox_receive_order_three_receives_give_a_b_and_c()
  })
}

///|
test "Timeout preserves the mailbox: a later message is the next receive" {
  @driver.run_virtual(() => {
    mailbox_timeout_preserves_the_mailbox_a_later_message_is_the_next_receive()
  })
}

///|
test "Poll after close: a poll on a closed empty mailbox continues as closed" {
  @driver.run_virtual(() => {
    mailbox_poll_after_close_a_poll_on_a_closed_empty_mailbox_continues_as_closed()
  })
}

///|
test "Skip an earlier message: select B, then receive A and C" {
  @driver.run_virtual(() => {
    mailbox_skip_an_earlier_message_select_b_then_receive_a_and_c()
  })
}

///|
test "Non-matches still occupy capacity, and a timed select keeps them" {
  @driver.run_virtual(() => {
    mailbox_non_matches_still_occupy_capacity_and_a_timed_select_keeps_them()
  })
}

///|
test "Full mailbox: the producer waits until the actor takes the queued message" {
  @driver.run_virtual(() => {
    mailbox_full_mailbox_the_producer_waits_until_the_actor_takes_the_queued_message()
  })
}

///|
test "Unbounded opt-in: more than 128 messages without a wait" {
  @driver.run_virtual(() => {
    mailbox_unbounded_opt_in_more_than_128_messages_without_a_wait()
  })
}

///|
test "Reenqueue keeps FIFO order: B then C" {
  @driver.run_virtual(() => mailbox_reenqueue_keeps_fifo_order_b_then_c())
}

///|
test "Unit test of a protocol: the test runner keeps the noise in order" {
  @driver.run_virtual(() => {
    mailbox_unit_test_of_a_protocol_the_test_runner_keeps_the_noise_in_order()
  })
}

///|
test "Concurrent requests: each caller receives only its own reply" {
  @driver.run_virtual(() => {
    request_concurrent_requests_each_caller_receives_only_its_own_reply()
  })
}

///|
test "Duplicate or late reply: the duplicate reports expired and the actor goes on" {
  @driver.run_virtual(() => {
    request_duplicate_or_late_reply_the_duplicate_reports_expired_and_the_actor_goes_on()
  })
}

///|
test "Different replies in one protocol: an Int and a String" {
  @driver.run_virtual(() => {
    request_different_replies_in_one_protocol_an_int_and_a_string()
  })
}

///|
test "Explicit indefinite wait: the ask wakes with closed" {
  @driver.run_virtual(() => {
    request_explicit_indefinite_wait_the_ask_wakes_with_closed()
  })
}

///|
test "Actor fails before replying: every caller wakes with the cause" {
  @driver.run_virtual(() => {
    request_actor_fails_before_replying_every_caller_wakes_with_the_cause()
  })
}

///|
test "Cancel a caller: the request changes the state and its reply expires" {
  @driver.run_virtual(() => {
    request_cancel_a_caller_the_request_changes_the_state_and_its_reply_expires()
  })
}

///|
test "Map an event to a protocol: the event enters the same mailbox" {
  @driver.run_virtual(() => {
    request_map_an_event_to_a_protocol_the_event_enters_the_same_mailbox()
  })
}

///|
test "Ask a custom destination: the ask returns the typed response" {
  @driver.run_virtual(() => {
    request_ask_a_custom_destination_the_ask_returns_the_typed_response()
  })
}

///|
test "Heterogeneous return types: an Int and a String from one service" {
  @driver.run_virtual(() => {
    service_heterogeneous_return_types_an_int_and_a_string_from_one_service()
  })
}

///|
test "Ask error permits later calls: the next call sees the change" {
  @driver.run_virtual(() => {
    service_ask_error_permits_later_calls_the_next_call_sees_the_change()
  })
}

///|
test "Tell failure reaches owner: the service ends, cleans up and fails the scope" {
  @driver.run_virtual(() => {
    service_tell_failure_reaches_owner_the_service_ends_cleans_up_and_fails_the_scope()
  })
}

///|
test "Close a service with queued calls: the queued caller wakes with closed" {
  @driver.run_virtual(() => {
    service_close_a_service_with_queued_calls_the_queued_caller_wakes_with_closed()
  })
}

///|
test "No explicit reply plumbing: a doubling responder answers 42" {
  @driver.run_virtual(() => {
    service_no_explicit_reply_plumbing_a_doubling_responder_answers_42()
  })
}

///|
test "Expected rejection: an error value goes to the caller and the next request works" {
  @driver.run_virtual(() => {
    service_expected_rejection_an_error_value_goes_to_the_caller_and_the_next_request_works()
  })
}

///|
test "Fan-out to actors: each actor gets one event without waiting for handlers" {
  @driver.run_virtual(() => {
    topic_fan_out_to_actors_each_actor_gets_one_event_without_waiting_for_handlers()
  })
}

///|
test "Scope removes subscriptions: a later publication excludes the subscriber" {
  @driver.run_virtual(() => {
    topic_scope_removes_subscriptions_a_later_publication_excludes_the_subscriber()
  })
}

///|
/// The protocol of the slow actor of the wasm-gc scenario.
priv enum Slow {
  Value(@actors.Reply[Int32])
}

///|
/// Spec actors, scenario "Actor runtime on wasm-gc": the actor replies
/// after a wait of 50 ms, and the virtual clock shows 50 ms.
test "an actor replies after a wait of 50 ms on the virtual clock" {
  let (reply, end) = @driver.run_virtual(() => {
    @actors.scope(scope => {
      let actor = scope.start((), (_, message : Slow) => {
        let Value(reply) = message
        @runtime.sleep(50)
        ignore(reply.send(7))
        Continue(())
      })
      let value = actor.ask(reply => Value(reply))
      (value, @runtime.now())
    })
  })
  assert_eq(reply, 7)
  assert_eq(end, 50L)
}

///|
test "routing selects one actor and observes its exact lifetime" {
  @driver.run_virtual(worker_routes)
}

///|
test "slot supervisors isolate a failed call and seal shutdown" {
  @driver.run_virtual(worker_sessions)
}

///|
test "a deadline kills just the blocked keyed session" {
  @driver.run_virtual(worker_deadline)
}

///|
test "managed pool keeps a cancelled session busy and prioritizes the shared queue" {
  @driver.run_virtual(managed_first_available)
}

///|
test "managed pool bounds producers and shuts down at capacity" {
  @driver.run_virtual(managed_admission)
}

///|
test "managed pool charges each waiting read and isolates keys and priorities" {
  @driver.run_virtual(managed_coalescing)
}

///|
test "managed pool distinguishes execution expiry and worker failure without replay" {
  @driver.run_virtual(managed_restart)
}

///|
test "managed pool prunes orphaned reads and excludes active calls from coalescing" {
  @driver.run_virtual(managed_cancelled_reads)
}

///|
test "managed pool excludes a request expiring at dispatch" {
  @driver.run_virtual(managed_at_dispatch)
}

///|
test "scaling pool fences an active key and preserves priority through handoff" {
  @driver.run_virtual(scaling_handoff)
}

///|
test "scaling pool avoids growth for a single hot key" {
  @driver.run_virtual(scaling_hot_key)
}

///|
test "scaling pool retains the original membership after failed startup" {
  @driver.run_virtual(scaling_rollback)
}

///|
test "scaling pool retires idle capacity before reusing the slot" {
  @driver.run_virtual(scaling_retirement)
}

///|
test "scaling pool cancels startup and settles waiting work at shutdown" {
  @driver.run_virtual(scaling_shutdown)
}

///|
test "managed pool transfers admission capacity and keeps equal requests separate by default" {
  @driver.run_virtual(managed_resume)
}

///|
test "managed pool rejects expired work after a slow handshake" {
  @driver.run_virtual(managed_slow_start)
}

///|
test "managed pool keeps a shared invocation alive until the last recipient leaves" {
  @driver.run_virtual(managed_shared_deadline)
}

///|
test "a blocked first handshake allows independent keyed growth" {
  @driver.run_virtual(scaling_cold_contention)
}

///|
test "managed pool retires when the final live reader expires" {
  @driver.run_virtual(managed_last_expiry)
}

///|
test "managed pool does not retry a temporary worker startup" {
  @driver.run_virtual(managed_temporary_start)
}

///|
test "managed pool applies restart budget to unexpected idle exits" {
  @driver.run_virtual(managed_idle_exit_budget)
}

///|
test "scatter_gather bounds concurrency and preserves original branch order" {
  @driver.run_virtual(coordination_concurrency_and_order)
}

///|
test "scatter_gather FirstSuccessful cancels slow branches" {
  @driver.run_virtual(coordination_first_successful_cancels_slow)
}

///|
test "scatter_gather Quorum fails early and cancels active branches" {
  @driver.run_virtual(coordination_quorum_unreachable_fails_early)
}

///|
test "scatter_gather BestEffort returns partial successes at deadline" {
  @driver.run_virtual(coordination_best_effort_deadline)
}

///|
test "scatter_gather external cancellation cleans up active branches" {
  @driver.run_virtual(coordination_external_cancel_cleans_up)
}

///|
test "map_reduce folds ManagedPool results in deterministic partition order" {
  @driver.run_virtual(coordination_map_reduce_with_managed_pool)
}

///|
test "service directory isolates saturated services and rejects unknown names" {
  @driver.run_virtual(service_directory_isolates_saturated_service)
}

///|
test "progressive pool delivers ordered partials and drops late updates after timeout" {
  @driver.run_virtual(progressive_pool_ordered_partials_and_late_drop)
}

///|
test "retry policy keeps no-replay default and bounds opt-in idempotent retries" {
  @driver.run_virtual(retry_policy_no_replay_default_and_idempotent_opt_in)
}

///|
test "heartbeat probe stays off by default and recovers unhealthy remote sessions" {
  @driver.run_virtual(
    heartbeat_probe_disabled_by_default_and_recovers_unhealthy_remote,
  )
}

///|
test "scatter_gather never starts branches at or after deadline expiry" {
  @driver.run_virtual(coordination_never_starts_expired_branches)
}
