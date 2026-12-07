# Eventing Bridges

Package: `moonrockz/moon-lander-eventing`

Shared bridge types for integrating `moonrockz/eventing` into Moon-Lander
applications across all four targets (`wasm`, `wasm-gc`, `js`, and `native`).
This root package depends only on `moonrockz/moon-lander-core`,
`moonrockz/moon-lander-logging`, and `moonrockz/eventing`.

## Error classification and structured properties

Classify every `@eventing.EventStoreError` into a typed `EventStoreErrorKind`
and `FailureDisposition` without matching error strings, and extract log
properties without leaking raw event payloads:

```mbt check
///|
test "classify and format store errors" {
  let stream_id = @eventing.StreamId("order-42")
  let err = @eventing.EventStoreError::ConcurrencyConflict(
    stream_id~,
    expected=@eventing.ExpectedVersion::NoStream,
    actual=Some(@eventing.StreamVersion::first()),
  )
  assert_eq(
    @eventing_bridge.classify_store_error(err),
    @eventing_bridge.EventStoreErrorKind::ConcurrencyConflict,
  )
  assert_eq(
    @eventing_bridge.store_error_disposition(err),
    @eventing_bridge.FailureDisposition::TransientConflict,
  )
  assert_true(@eventing_bridge.format_store_error(err).contains("order-42"))
  assert_true(@eventing_bridge.store_error_properties(err).length() >= 3)
}
```

## Safe clock adapter

Adapt an epoch-millisecond function into an `@eventing.Clock`. Negative readings
clamp to `@eventing.Timestamp::zero()` instead of raising or aborting:

```mbt check
///|
test "safe clock clamps negative readings" {
  let negative_clock = @eventing_bridge.clock_from_epoch_millis(() => -5L)
  assert_eq(negative_clock.now(), @eventing.Timestamp::zero())
  let valid_clock = @eventing_bridge.clock_from_epoch_millis(() => {
    1_700_000_000_000L
  })
  assert_eq(valid_clock.now().epoch_millis(), 1_700_000_000_000L)
}
```

## Retry backoff and failure policies

Use `AttemptCount`, `BackoffPolicy`, `FailureLimit`, and `FailurePolicy` to
compute overflow-safe retry delays and stop decisions purely:

```mbt check
///|
test "backoff and failure policies" {
  let backoff = @eventing_bridge.BackoffPolicy::new(
    initial_delay=@lander_core.TimeLimit::millis(100),
    max_delay=@lander_core.TimeLimit::millis(500),
    multiplier=2,
  )
  let policy = @eventing_bridge.FailurePolicy::StopAfter(
    max_failures=@eventing_bridge.FailureLimit::parse(2),
    backoff~,
  )
  let first = @eventing_bridge.AttemptCount::first()
  assert_eq(
    policy.decide(consecutive_failures=first),
    @eventing_bridge.FailureDecision::Retry(
      delay=@lander_core.TimeLimit::millis(100),
    ),
  )
  assert_eq(
    policy.decide(consecutive_failures=first.next()),
    @eventing_bridge.FailureDecision::Stop,
  )
}
```

## Secret-safe logging and composable telemetry

Enrich a Moon-Lander logger with stream, projection, and correlation/causation
identifiers while omitting custom metadata entries by default. Record typed
`EventingTelemetryEvent` values through immutable, composable
`EventingObserver` instances:

```mbt check
///|
test "logging enrichment and observer composition" {
  let memory = @logging.MemoryLogger::new()
  let metadata = @eventing.EventMetadata(
    correlation_id=@eventing.CorrelationId("corr-1"),
    custom={ "auth_token": "secret" },
  )
  let enriched = @eventing_bridge.logger_with_metadata(memory, metadata)
  enriched.info("Command accepted", [])
  assert_eq(@eventing_bridge.metadata_properties(metadata), [
    ("eventing.correlation_id", @json.Json::string("corr-1")),
  ])
  let seen : Array[Int32] = []
  let combined = @eventing_bridge.EventingObserver::from_logger(memory).combine(
    @eventing_bridge.EventingObserver::new(_ => seen.push(1)),
  )
  combined.record(
    @eventing_bridge.EventingTelemetryEvent::ProjectionStopped(
      projection=@eventing.ProjectionName("order-summary"),
      reason=@eventing_bridge.ProjectionStopReason::GracefulStop,
    ),
  )
  assert_eq(seen, [1])
  assert_eq(memory.events().length(), 2)
}
```
