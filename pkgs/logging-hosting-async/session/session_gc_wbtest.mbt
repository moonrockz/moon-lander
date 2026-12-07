///|
test "custom destination receives captured record and rendered text (wasm-gc)" {
  @driver.run_virtual(() => case_custom_destination_receives_record_and_text())
}

///|
test "accepted events reach each destination in order with one captured time (wasm-gc)" {
  @driver.run_virtual(() => case_accepted_events_reach_destinations_in_order())
}

///|
test "each destination writes only the levels at or above its minimum (wasm-gc)" {
  @driver.run_virtual(() => case_destination_minimum_levels())
}

///|
test "a stalled writer bounds the queue by count and keeps the order (wasm-gc)" {
  @driver.run_virtual(() => case_stalled_writer_bounds_queue_by_count())
}

///|
test "the byte limit counts every destination and the in-flight record (wasm-gc)" {
  @driver.run_virtual(() => {
    case_byte_limit_counts_every_destination_and_in_flight()
  })
}

///|
test "an oversized record is counted and does not evict earlier records (wasm-gc)" {
  @driver.run_virtual(() => case_oversized_record_counted_without_eviction())
}

///|
test "a failed destination stops, counts undelivered records, and the others continue (wasm-gc)" {
  @driver.run_virtual(() => case_failed_destination_stops_and_others_continue())
}

///|
test "a log call from the observer is dropped as reentrant (wasm-gc)" {
  @driver.run_virtual(() => case_log_call_from_observer_is_reentrant())
}

///|
test "a log call from the Show of an error is dropped as reentrant (wasm-gc)" {
  @driver.run_virtual(() => case_log_call_from_error_show_is_reentrant())
}

///|
test "close is idempotent and a late event is counted as closed (wasm-gc)" {
  @driver.run_virtual(() => case_close_idempotent_and_late_event_closed())
}

///|
test "cancelling hosted close still drains once and concurrent finalization waits (wasm-gc)" {
  @driver.run_virtual(() => case_cancelling_hosted_close_drains_once())
}

///|
test "drain waits for its barrier while producers continue (wasm-gc)" {
  @driver.run_virtual(() => {
    case_drain_waits_for_barrier_while_producers_continue()
  })
}

///|
test "a drain timeout ends close and counts the records it did not write (wasm-gc)" {
  @driver.run_virtual(() => {
    case_drain_timeout_ends_close_and_counts_undelivered()
  })
}

///|
test "with_outputs closes the session when the body raises (wasm-gc)" {
  @driver.run_virtual(() => case_with_outputs_closes_when_body_raises())
}

///|
test "a drain after a drain timeout returns false at once (wasm-gc)" {
  @driver.run_virtual(() => case_drain_after_timeout_returns_false())
}

///|
test "a timeout at the second destination counts the front record once (wasm-gc)" {
  @driver.run_virtual(() => {
    case_timeout_at_second_destination_counts_front_once()
  })
}

///|
test "per-sink FilterRules route categories differently and enabled_for short-circuits (wasm-gc)" {
  @driver.run_virtual(() => case_per_sink_filter_rules_route_categories())
}

///|
test "live FilterSwitch updates active session destinations without restart (wasm-gc)" {
  @driver.run_virtual(() => case_live_filter_switch_updates_active_session())
}

///|
test "filter switch mutation during clock capture cannot admit a zero-destination record (wasm-gc)" {
  @driver.run_virtual(() => case_filter_switch_mutation_during_clock_capture())
}
