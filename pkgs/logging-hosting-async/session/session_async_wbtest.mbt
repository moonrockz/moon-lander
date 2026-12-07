///|
async test "custom destination receives captured record and rendered text" {
  case_custom_destination_receives_record_and_text()
}

///|
async test "accepted events reach each destination in order with one captured time" {
  case_accepted_events_reach_destinations_in_order()
}

///|
async test "each destination writes only the levels at or above its minimum" {
  case_destination_minimum_levels()
}

///|
async test "a stalled writer bounds the queue by count and keeps the order" {
  case_stalled_writer_bounds_queue_by_count()
}

///|
async test "the byte limit counts every destination and the in-flight record" {
  case_byte_limit_counts_every_destination_and_in_flight()
}

///|
async test "an oversized record is counted and does not evict earlier records" {
  case_oversized_record_counted_without_eviction()
}

///|
async test "a failed destination stops, counts undelivered records, and the others continue" {
  case_failed_destination_stops_and_others_continue()
}

///|
async test "a log call from the observer is dropped as reentrant" {
  case_log_call_from_observer_is_reentrant()
}

///|
async test "a log call from the Show of an error is dropped as reentrant" {
  case_log_call_from_error_show_is_reentrant()
}

///|
async test "close is idempotent and a late event is counted as closed" {
  case_close_idempotent_and_late_event_closed()
}

///|
async test "cancelling hosted close still drains once and concurrent finalization waits" {
  case_cancelling_hosted_close_drains_once()
}

///|
async test "drain waits for its barrier while producers continue" {
  case_drain_waits_for_barrier_while_producers_continue()
}

///|
async test "a drain timeout ends close and counts the records it did not write" {
  case_drain_timeout_ends_close_and_counts_undelivered()
}

///|
async test "with_outputs closes the session when the body raises" {
  case_with_outputs_closes_when_body_raises()
}

///|
async test "a drain after a drain timeout returns false at once" {
  case_drain_after_timeout_returns_false()
}

///|
async test "a timeout at the second destination counts the front record once" {
  case_timeout_at_second_destination_counts_front_once()
}

///|
async test "per-sink FilterRules route categories differently and enabled_for short-circuits" {
  case_per_sink_filter_rules_route_categories()
}

///|
async test "live FilterSwitch updates active session destinations without restart" {
  case_live_filter_switch_updates_active_session()
}

///|
async test "filter switch mutation during clock capture cannot admit a zero-destination record" {
  case_filter_switch_mutation_during_clock_capture()
}
