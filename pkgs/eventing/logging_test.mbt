///|
fn find_entry(
  entries : Array[(String, @json.Json)],
  key : String,
) -> @json.Json? {
  for entry in entries {
    if entry.0 == key {
      return Some(entry.1)
    }
  }
  None
}

///|
test "logger enrichment adds stream and projection context properties" {
  let memory = @logging.MemoryLogger::new()
  let stream_id = @eventing.StreamId("order-100")
  let stream_type = @eventing.StreamType("order")
  let projection = @eventing.ProjectionName("order-summary")
  let stream_only = @eventing_bridge.logger_with_stream(memory, stream_id)
  stream_only.info("Stream event", [])
  let with_type = @eventing_bridge.logger_with_stream(
    memory,
    stream_id,
    stream_type~,
  )
  with_type.info("Typed stream event", [])
  let proj_logger = @eventing_bridge.logger_with_projection(memory, projection)
  proj_logger.info("Projection event", [])
  let events = memory.events()
  assert_eq(events.length(), 3)
  assert_eq(
    find_entry(events[0].context(), "eventing.stream_id"),
    Some(@json.Json::string("order-100")),
  )
  assert_eq(find_entry(events[0].context(), "eventing.stream_type"), None)
  assert_eq(
    find_entry(events[1].context(), "eventing.stream_id"),
    Some(@json.Json::string("order-100")),
  )
  assert_eq(
    find_entry(events[1].context(), "eventing.stream_type"),
    Some(@json.Json::string("order")),
  )
  assert_eq(
    find_entry(events[2].context(), "eventing.projection"),
    Some(@json.Json::string("order-summary")),
  )
}

///|
test "metadata enrichment logs correlation and causation identifiers and omits custom secrets" {
  let memory = @logging.MemoryLogger::new()
  let correlation_id = @eventing.CorrelationId("corr-123")
  let causation_id = @eventing.CausationId("cause-456")
  let metadata = @eventing.EventMetadata(correlation_id~, causation_id~, custom={
    "auth_token": "super-secret-jwt",
    "ssn": "123-45-6789",
  })
  let props = @eventing_bridge.metadata_properties(metadata)
  assert_eq(props, [
    ("eventing.correlation_id", @json.Json::string("corr-123")),
    ("eventing.causation_id", @json.Json::string("cause-456")),
  ])
  let enriched = @eventing_bridge.logger_with_metadata(memory, metadata)
  enriched.info("Command received", [])
  let custom_only = @eventing.EventMetadata::empty().with_custom(
    "auth_token", "another-secret",
  )
  assert_eq(@eventing_bridge.metadata_properties(custom_only), [])
  let enriched_custom_only = @eventing_bridge.logger_with_metadata(
    memory, custom_only,
  )
  enriched_custom_only.info("Custom only", [])
  let events = memory.events()
  assert_eq(events.length(), 2)
  assert_eq(
    find_entry(events[0].context(), "eventing.correlation_id"),
    Some(@json.Json::string("corr-123")),
  )
  assert_eq(
    find_entry(events[0].context(), "eventing.causation_id"),
    Some(@json.Json::string("cause-456")),
  )
  assert_eq(find_entry(events[0].all_properties(), "auth_token"), None)
  assert_eq(find_entry(events[0].all_properties(), "eventing.auth_token"), None)
  assert_eq(find_entry(events[0].all_properties(), "ssn"), None)
  for pair in events[0].all_properties() {
    assert_false(pair.1.stringify().contains("super-secret-jwt"))
    assert_false(pair.1.stringify().contains("123-45-6789"))
  }
  assert_eq(events[1].context(), [])
}

///|
test "EventCount and PublishFailurePosition smart constructors enforce bounds on each side of every limit" {
  for bad in [@int.MIN_VALUE, -1] {
    let err = try {
      ignore(@eventing_bridge.EventCount::parse(bad))
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(Negative(value~)) else {
      fail("expected Negative for \{bad}")
    }
    assert_eq(value, bad)
    assert_true(err.unwrap().message().contains(bad.to_string()))
  }
  let zero = @eventing_bridge.EventCount::zero()
  assert_eq(zero.to_int(), 0)
  assert_eq(zero.to_string(), "0")
  assert_eq(@eventing_bridge.EventCount::parse(0), zero)
  let one = @eventing_bridge.EventCount::parse(1)
  assert_eq(one.to_int(), 1)
  assert_true(zero < one)
  // PublishFailurePosition rejects non-positive committed_count.
  for bad_count in [@int.MIN_VALUE, -1, 0] {
    let err = try {
      ignore(
        @eventing_bridge.PublishFailurePosition::parse(
          committed_count=bad_count,
          failed_event_index=0,
        ),
      )
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(NonPositiveCommittedCount(committed_count~)) else {
      fail("expected NonPositiveCommittedCount for \{bad_count}")
    }
    assert_eq(committed_count, bad_count)
    assert_true(err.unwrap().message().contains(bad_count.to_string()))
  }
  // PublishFailurePosition rejects negative or out-of-range failed_event_index.
  for pair in [(1, -1), (1, 1), (1, 5), (3, -1), (3, 3), (3, 4)] {
    let (count, idx) = pair
    let err = try {
      ignore(
        @eventing_bridge.PublishFailurePosition::parse(
          committed_count=count,
          failed_event_index=idx,
        ),
      )
      None
    } catch {
      e => Some(e)
    }
    guard err is Some(IndexOutOfBounds(committed_count~, failed_event_index~)) else {
      fail("expected IndexOutOfBounds for (\{count}, \{idx})")
    }
    assert_eq(committed_count, count)
    assert_eq(failed_event_index, idx)
    assert_true(err.unwrap().message().contains(idx.to_string()))
  }
  // Valid boundary values: (1, 0), (3, 0), and (3, 2).
  let single = @eventing_bridge.PublishFailurePosition::parse(
    committed_count=1,
    failed_event_index=0,
  )
  assert_eq(single.committed_count(), 1)
  assert_eq(single.failed_event_index(), 0)
  let last = @eventing_bridge.PublishFailurePosition::parse(
    committed_count=3,
    failed_event_index=2,
  )
  assert_eq(last.committed_count(), 3)
  assert_eq(last.failed_event_index(), 2)
}

///|
test "EventingObserver::from_logger logs lifecycle events with expected levels and properties" {
  let memory = @logging.MemoryLogger::new()
  let observer = @eventing_bridge.EventingObserver::from_logger(memory)
  let stream_id = @eventing.StreamId("order-1")
  let stream_type = @eventing.StreamType("order")
  let projection = @eventing.ProjectionName("order-summary")
  let pos = @eventing.GlobalPosition::first()
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type=Some(stream_type),
      outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
      emitted_count=@eventing_bridge.EventCount::parse(2),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type=None,
      outcome=@eventing_bridge.CommandOutcomeKind::NoOp,
      emitted_count=@eventing_bridge.EventCount::zero(),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
      stream_id~,
      stream_type=None,
      outcome=@eventing_bridge.CommandOutcomeKind::Rejected,
      emitted_count=@eventing_bridge.EventCount::zero(),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandFailed(
      stream_id~,
      stream_type=Some(stream_type),
      error_kind=@eventing_bridge.EventStoreErrorKind::ConcurrencyConflict,
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandFailed(
      stream_id~,
      stream_type=None,
      error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
      stream_id~,
      failure=@eventing_bridge.PublishFailurePosition::parse(
        committed_count=3,
        failed_event_index=1,
      ),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
      projection~,
      events_processed=@eventing_bridge.EventCount::zero(),
      last_position=None,
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::BatchProcessed(
      projection~,
      events_processed=@eventing_bridge.EventCount::parse(4),
      last_position=Some(pos),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::BatchFailed(
      projection~,
      error_kind=@eventing_bridge.EventStoreErrorKind::Storage,
      consecutive_failures=@eventing_bridge.AttemptCount::parse(2),
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection~,
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection~,
      reason=@eventing_bridge.ProjectionStopReason::Cancelled,
    ),
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection~,
      reason=@eventing_bridge.ProjectionStopReason::Failed(
        @eventing_bridge.EventStoreErrorKind::Codec,
      ),
    ),
  )
  let events = memory.events()
  assert_eq(events.length(), 12)
  // Normal outcomes: Information or Debug.
  assert_eq(events[0].level, @logging.Level::Information)
  assert_eq(
    find_entry(events[0].context(), "eventing.stream_id"),
    Some(@json.Json::string("order-1")),
  )
  assert_eq(
    find_entry(events[0].context(), "eventing.stream_type"),
    Some(@json.Json::string("order")),
  )
  assert_eq(events[0].property("outcome"), Some(@json.Json::string("accepted")))
  assert_eq(events[0].property("emitted_count"), Some(@json.Json::number(2.0)))
  assert_eq(events[1].level, @logging.Level::Debug)
  assert_eq(events[2].level, @logging.Level::Debug)
  // Retryable conflict command failure: Warning; terminal command failure: Error.
  assert_eq(events[3].level, @logging.Level::Warning)
  assert_eq(
    events[3].property("error_kind"),
    Some(@json.Json::string("concurrency_conflict")),
  )
  assert_eq(events[4].level, @logging.Level::Error)
  // Post-commit publish failure: Error.
  assert_eq(events[5].level, @logging.Level::Error)
  assert_eq(
    events[5].property("committed_count"),
    Some(@json.Json::number(3.0)),
  )
  assert_eq(
    events[5].property("failed_event_index"),
    Some(@json.Json::number(1.0)),
  )
  // Batch processed: Debug when empty, Information when non-empty.
  assert_eq(events[6].level, @logging.Level::Debug)
  assert_eq(events[7].level, @logging.Level::Information)
  assert_eq(
    find_entry(events[7].context(), "eventing.projection"),
    Some(@json.Json::string("order-summary")),
  )
  assert_eq(events[7].property("last_position"), Some(@json.Json::string("1")))
  // Batch failed: Warning.
  assert_eq(events[8].level, @logging.Level::Warning)
  assert_eq(
    events[8].property("consecutive_failures"),
    Some(@json.Json::number(2.0)),
  )
  // Projection stopped: Information for GracefulStop/Cancelled, Error for Failed.
  assert_eq(events[9].level, @logging.Level::Information)
  assert_eq(
    events[9].property("stop_reason"),
    Some(@json.Json::string("graceful_stop")),
  )
  assert_eq(events[10].level, @logging.Level::Information)
  assert_eq(events[11].level, @logging.Level::Error)
  assert_eq(
    events[11].property("error_kind"),
    Some(@json.Json::string("codec")),
  )
}

///|
test "EventingObserver::combine fans out in order without mutating original observers" {
  let trace : Array[String] = []
  let first = @eventing_bridge.EventingObserver::new(_ => trace.push("first"))
  let second = @eventing_bridge.EventingObserver::new(_ => trace.push("second"))
  let combined = first.combine(second)
  let noop = @eventing_bridge.EventingObserver::noop()
  let projection = @eventing.ProjectionName("orders")
  let event = @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
    projection~,
    reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
  )
  noop.record(event)
  assert_eq(trace, [])
  combined.record(event)
  assert_eq(trace, ["first", "second"])
  // Recording on original observers proves neither was mutated by combine.
  first.record(event)
  second.record(event)
  assert_eq(trace, ["first", "second", "first", "second"])
}
