///|
fn prop_value(props : Array[(String, @json.Json)], key : String) -> @json.Json? {
  for entry in props {
    if entry.0 == key {
      return Some(entry.1)
    }
  }
  None
}

///|
test "classify_store_error and store_error_disposition cover every EventStoreError and CodecError case without string matching" {
  let stream_id = @eventing.StreamId("order-42")
  let event_id = @eventing.EventId("evt-1")
  let event_type = @eventing.EventType("OrderPlaced")
  let v1 = @eventing.StreamVersion::first()
  let conflict = @eventing.EventStoreError::ConcurrencyConflict(
    stream_id~,
    expected=@eventing.ExpectedVersion::Exact(v1),
    actual=Some(v1.next()),
  )
  assert_eq(
    @eventing_bridge.classify_store_error(conflict),
    @eventing_bridge.EventStoreErrorKind::ConcurrencyConflict,
  )
  assert_eq(
    @eventing_bridge.store_error_disposition(conflict),
    @eventing_bridge.FailureDisposition::TransientConflict,
  )
  let duplicate = @eventing.EventStoreError::DuplicateEventId(
    stream_id~,
    event_id~,
  )
  assert_eq(
    @eventing_bridge.classify_store_error(duplicate),
    @eventing_bridge.EventStoreErrorKind::DuplicateEventId,
  )
  assert_eq(
    @eventing_bridge.store_error_disposition(duplicate),
    @eventing_bridge.FailureDisposition::Duplicate,
  )
  let codec_cases : Array[@eventing.CodecError] = [
    @eventing.CodecError::UnknownEventType(event_type~),
    @eventing.CodecError::PayloadMismatch(
      event_type~,
      expected=@eventing.PayloadKind::Json,
      actual=@eventing.PayloadKind::Binary,
    ),
    @eventing.CodecError::MalformedPayload(
      event_type~,
      reason="concurrency conflict decoy text",
    ),
    @eventing.CodecError::EncodeFailed(reason="duplicate event decoy text"),
    @eventing.CodecError::UpcastFailed(event_type~, reason="missing v2 field"),
  ]
  for codec_error in codec_cases {
    let store_error = @eventing.EventStoreError::CodecError(codec_error)
    assert_eq(
      @eventing_bridge.classify_store_error(store_error),
      @eventing_bridge.EventStoreErrorKind::Codec,
    )
    assert_eq(
      @eventing_bridge.store_error_disposition(store_error),
      @eventing_bridge.FailureDisposition::Permanent,
    )
  }
  // Message text mentioning "concurrency conflict" or "duplicate" must not alter classification.
  let invalid = @eventing.EventStoreError::InvalidStream(
    stream_id~,
    reason="concurrency conflict in text only",
  )
  assert_eq(
    @eventing_bridge.classify_store_error(invalid),
    @eventing_bridge.EventStoreErrorKind::InvalidStream,
  )
  assert_eq(
    @eventing_bridge.store_error_disposition(invalid),
    @eventing_bridge.FailureDisposition::Permanent,
  )
  let storage = @eventing.EventStoreError::StorageError(
    reason="duplicate event id in text only",
  )
  assert_eq(
    @eventing_bridge.classify_store_error(storage),
    @eventing_bridge.EventStoreErrorKind::Storage,
  )
  assert_eq(
    @eventing_bridge.store_error_disposition(storage),
    @eventing_bridge.FailureDisposition::Permanent,
  )
}

///|
test "format_store_error formats every EventStoreError and CodecError case clearly" {
  let stream_id = @eventing.StreamId("order-42")
  let event_id = @eventing.EventId("evt-7")
  let event_type = @eventing.EventType("OrderPlaced")
  let v1 = @eventing.StreamVersion::first()
  let v2 = v1.next()
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::ConcurrencyConflict(
        stream_id~,
        expected=@eventing.ExpectedVersion::NoStream,
        actual=Some(v1),
      ),
    ),
    "Concurrency conflict on stream 'order-42': expected no_stream, actual 1",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::ConcurrencyConflict(
        stream_id~,
        expected=@eventing.ExpectedVersion::Exact(v2),
        actual=None,
      ),
    ),
    "Concurrency conflict on stream 'order-42': expected exact(2), actual none",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::ConcurrencyConflict(
        stream_id~,
        expected=@eventing.ExpectedVersion::StreamExists,
        actual=None,
      ),
    ),
    "Concurrency conflict on stream 'order-42': expected stream_exists, actual none",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::ConcurrencyConflict(
        stream_id~,
        expected=@eventing.ExpectedVersion::Any,
        actual=None,
      ),
    ),
    "Concurrency conflict on stream 'order-42': expected any, actual none",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::DuplicateEventId(stream_id~, event_id~),
    ),
    "Duplicate event id 'evt-7' on stream 'order-42'",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::CodecError(
        @eventing.CodecError::UnknownEventType(event_type~),
      ),
    ),
    "Codec error: unknown event type 'OrderPlaced'",
  )
  assert_eq(
    @eventing_bridge.format_store_error(
      @eventing.EventStoreError::CodecError(
        @eventing.CodecError::PayloadMismatch(
          event_type~,
          expected=@eventing.PayloadKind::Json,
          actual=@eventing.PayloadKind::Binary,
        ),
      ),
    ),
    "Codec error for event type 'OrderPlaced': expected json payload, got binary",
  )
  let secret = "{\"credit_card\":\"4111-1111\"}"
  let malformed_msg = @eventing_bridge.format_store_error(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::MalformedPayload(event_type~, reason=secret),
    ),
  )
  assert_eq(
    malformed_msg, "Codec error for event type 'OrderPlaced': malformed payload",
  )
  assert_false(malformed_msg.contains("4111"))
  let encode_msg = @eventing_bridge.format_store_error(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::EncodeFailed(reason=secret),
    ),
  )
  assert_eq(encode_msg, "Codec error: encode failed")
  assert_false(encode_msg.contains("4111"))
  let upcast_msg = @eventing_bridge.format_store_error(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::UpcastFailed(event_type~, reason=secret),
    ),
  )
  assert_eq(
    upcast_msg, "Codec error for event type 'OrderPlaced': upcast failed",
  )
  assert_false(upcast_msg.contains("4111"))
  let invalid_msg = @eventing_bridge.format_store_error(
    @eventing.EventStoreError::InvalidStream(stream_id~, reason=secret),
  )
  assert_eq(invalid_msg, "Invalid stream 'order-42'")
  assert_false(invalid_msg.contains("4111"))
  let storage_msg = @eventing_bridge.format_store_error(
    @eventing.EventStoreError::StorageError(reason=secret),
  )
  assert_eq(storage_msg, "Event store storage error")
  assert_false(storage_msg.contains("4111"))
}

///|
test "store_error_properties emits typed identifiers and omits raw payloads or reasons" {
  let stream_id = @eventing.StreamId("order-99")
  let event_id = @eventing.EventId("evt-99")
  let event_type = @eventing.EventType("OrderConfirmed")
  let v1 = @eventing.StreamVersion::first()
  let conflict_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::ConcurrencyConflict(
      stream_id~,
      expected=@eventing.ExpectedVersion::Exact(v1),
      actual=Some(v1.next()),
    ),
  )
  assert_eq(
    prop_value(conflict_props, "eventing.error_kind"),
    Some(@json.Json::string("concurrency_conflict")),
  )
  assert_eq(
    prop_value(conflict_props, "eventing.disposition"),
    Some(@json.Json::string("transient_conflict")),
  )
  assert_eq(
    prop_value(conflict_props, "eventing.stream_id"),
    Some(@json.Json::string("order-99")),
  )
  assert_eq(
    prop_value(conflict_props, "eventing.expected_version"),
    Some(@json.Json::string("exact(1)")),
  )
  assert_eq(
    prop_value(conflict_props, "eventing.actual_version"),
    Some(@json.Json::string("2")),
  )
  let conflict_none_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::ConcurrencyConflict(
      stream_id~,
      expected=@eventing.ExpectedVersion::StreamExists,
      actual=None,
    ),
  )
  assert_eq(prop_value(conflict_none_props, "eventing.actual_version"), None)
  let dup_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::DuplicateEventId(stream_id~, event_id~),
  )
  assert_eq(
    prop_value(dup_props, "eventing.error_kind"),
    Some(@json.Json::string("duplicate_event_id")),
  )
  assert_eq(
    prop_value(dup_props, "eventing.stream_id"),
    Some(@json.Json::string("order-99")),
  )
  assert_eq(
    prop_value(dup_props, "eventing.event_id"),
    Some(@json.Json::string("evt-99")),
  )
  // Codec errors include event_type when present and never include raw payload/secret text.
  let secret = "{\"credit_card\":\"4111-1111\"}"
  let malformed_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::MalformedPayload(event_type~, reason=secret),
    ),
  )
  assert_eq(
    prop_value(malformed_props, "eventing.error_kind"),
    Some(@json.Json::string("codec")),
  )
  assert_eq(
    prop_value(malformed_props, "eventing.codec_error"),
    Some(@json.Json::string("malformed_payload")),
  )
  assert_eq(
    prop_value(malformed_props, "eventing.event_type"),
    Some(@json.Json::string("OrderConfirmed")),
  )
  for entry in malformed_props {
    assert_false(entry.1.stringify().contains("4111"))
  }
  let mismatch_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::PayloadMismatch(
        event_type~,
        expected=@eventing.PayloadKind::Json,
        actual=@eventing.PayloadKind::Binary,
      ),
    ),
  )
  assert_eq(
    prop_value(mismatch_props, "eventing.event_type"),
    Some(@json.Json::string("OrderConfirmed")),
  )
  assert_eq(
    prop_value(mismatch_props, "eventing.expected_payload"),
    Some(@json.Json::string("json")),
  )
  assert_eq(
    prop_value(mismatch_props, "eventing.actual_payload"),
    Some(@json.Json::string("binary")),
  )
  let encode_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::EncodeFailed(reason=secret),
    ),
  )
  assert_eq(
    prop_value(encode_props, "eventing.codec_error"),
    Some(@json.Json::string("encode_failed")),
  )
  assert_eq(prop_value(encode_props, "eventing.event_type"), None)
  for entry in encode_props {
    assert_false(entry.1.stringify().contains("4111"))
  }
  let unknown_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::UnknownEventType(event_type~),
    ),
  )
  assert_eq(
    prop_value(unknown_props, "eventing.error_kind"),
    Some(@json.Json::string("codec")),
  )
  assert_eq(
    prop_value(unknown_props, "eventing.codec_error"),
    Some(@json.Json::string("unknown_event_type")),
  )
  assert_eq(
    prop_value(unknown_props, "eventing.event_type"),
    Some(@json.Json::string("OrderConfirmed")),
  )
  let upcast_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::CodecError(
      @eventing.CodecError::UpcastFailed(event_type~, reason=secret),
    ),
  )
  assert_eq(
    prop_value(upcast_props, "eventing.error_kind"),
    Some(@json.Json::string("codec")),
  )
  assert_eq(
    prop_value(upcast_props, "eventing.codec_error"),
    Some(@json.Json::string("upcast_failed")),
  )
  assert_eq(
    prop_value(upcast_props, "eventing.event_type"),
    Some(@json.Json::string("OrderConfirmed")),
  )
  for entry in upcast_props {
    assert_false(entry.1.stringify().contains("4111"))
  }
  let invalid_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::InvalidStream(stream_id~, reason=secret),
  )
  assert_eq(
    prop_value(invalid_props, "eventing.error_kind"),
    Some(@json.Json::string("invalid_stream")),
  )
  assert_eq(
    prop_value(invalid_props, "eventing.stream_id"),
    Some(@json.Json::string("order-99")),
  )
  for entry in invalid_props {
    assert_false(entry.1.stringify().contains("4111"))
  }
  let storage_props = @eventing_bridge.store_error_properties(
    @eventing.EventStoreError::StorageError(reason=secret),
  )
  assert_eq(
    prop_value(storage_props, "eventing.error_kind"),
    Some(@json.Json::string("storage")),
  )
  assert_eq(storage_props.length(), 2)
}

///|
test "clock_from_epoch_millis preserves non-negative readings and clamps negative readings to zero" {
  let readings : Array[Int64] = [
    @int64.MIN_VALUE,
    -1000L,
    -1L,
    0L,
    1L,
    1_700_000_000_000L,
    @int64.MAX_VALUE,
  ]
  let mut index = 0
  let clock = @eventing_bridge.clock_from_epoch_millis(fn() {
    let value = readings[index]
    index += 1
    value
  })
  assert_eq(clock.now(), @eventing.Timestamp::zero())
  assert_eq(clock.now(), @eventing.Timestamp::zero())
  assert_eq(clock.now(), @eventing.Timestamp::zero())
  assert_eq(clock.now(), @eventing.Timestamp::zero())
  assert_eq(clock.now().epoch_millis(), 1L)
  assert_eq(clock.now().epoch_millis(), 1_700_000_000_000L)
  assert_eq(clock.now().epoch_millis(), @int64.MAX_VALUE)
}
