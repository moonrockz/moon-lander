///|
/// Typed classification of `@eventing.EventStoreError` without string matching.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum EventStoreErrorKind {
  /// The stream version did not match the expected version.
  ConcurrencyConflict
  /// The event identifier already exists on the stream.
  DuplicateEventId
  /// Event encoding, decoding, or upcasting failed.
  Codec
  /// The stream identifier or stream state is not valid for the operation.
  InvalidStream
  /// The backing storage operation failed.
  Storage
}

///|
pub extend EventStoreErrorKind with Eq::{equal, not_equal}

///|
pub extend EventStoreErrorKind with Hash::{hash, hash_combine}

///|
pub extend EventStoreErrorKind with @debug.Debug::{to_repr}

///|
/// Return the stable snake-case name of `self`.
pub fn EventStoreErrorKind::as_string(self : EventStoreErrorKind) -> String {
  match self {
    ConcurrencyConflict => "concurrency_conflict"
    DuplicateEventId => "duplicate_event_id"
    Codec => "codec"
    InvalidStream => "invalid_stream"
    Storage => "storage"
  }
}

///|
pub impl Show for EventStoreErrorKind with fn output(self, logger) {
  logger.write_string(self.as_string())
}

///|
pub extend EventStoreErrorKind with Show::{to_string}

///|
/// Operational failure disposition for an `@eventing.EventStoreError`.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum FailureDisposition {
  /// A retryable optimistic-concurrency conflict.
  TransientConflict
  /// A duplicate event identifier rejection.
  Duplicate
  /// A non-conflict failure.
  Permanent
}

///|
pub extend FailureDisposition with Eq::{equal, not_equal}

///|
pub extend FailureDisposition with Hash::{hash, hash_combine}

///|
pub extend FailureDisposition with @debug.Debug::{to_repr}

///|
/// Return the stable snake-case name of `self`.
pub fn FailureDisposition::as_string(self : FailureDisposition) -> String {
  match self {
    TransientConflict => "transient_conflict"
    Duplicate => "duplicate"
    Permanent => "permanent"
  }
}

///|
pub impl Show for FailureDisposition with fn output(self, logger) {
  logger.write_string(self.as_string())
}

///|
pub extend FailureDisposition with Show::{to_string}

///|
/// Classify `error` into a typed `EventStoreErrorKind` without inspecting
/// message strings.
pub fn classify_store_error(
  error : @eventing.EventStoreError,
) -> EventStoreErrorKind {
  match error {
    ConcurrencyConflict(..) => ConcurrencyConflict
    DuplicateEventId(..) => DuplicateEventId
    CodecError(_) => Codec
    InvalidStream(..) => InvalidStream
    StorageError(..) => Storage
  }
}

///|
/// Return the operational `FailureDisposition` of `error` without inspecting
/// message strings.
pub fn store_error_disposition(
  error : @eventing.EventStoreError,
) -> FailureDisposition {
  match error {
    ConcurrencyConflict(..) => TransientConflict
    DuplicateEventId(..) => Duplicate
    CodecError(_) | InvalidStream(..) | StorageError(..) => Permanent
  }
}

///|
fn format_expected_version(expected : @eventing.ExpectedVersion) -> String {
  match expected {
    Any => "any"
    NoStream => "no_stream"
    StreamExists => "stream_exists"
    Exact(version) => "exact(\{version.to_int64()})"
  }
}

///|
fn format_actual_version(actual : @eventing.StreamVersion?) -> String {
  match actual {
    Some(version) => version.to_int64().to_string()
    None => "none"
  }
}

///|
fn format_payload_kind(kind : @eventing.PayloadKind) -> String {
  match kind {
    Json => "json"
    Binary => "binary"
  }
}

///|
fn codec_error_kind_name(error : @eventing.CodecError) -> String {
  match error {
    UnknownEventType(..) => "unknown_event_type"
    PayloadMismatch(..) => "payload_mismatch"
    MalformedPayload(..) => "malformed_payload"
    EncodeFailed(..) => "encode_failed"
    UpcastFailed(..) => "upcast_failed"
  }
}

///|
/// Format `error` as a human-readable message using only typed identifiers and
/// error classifications. Unrestricted error `reason` strings are omitted so
/// raw event payloads or secrets never leak into formatted messages.
pub fn format_store_error(error : @eventing.EventStoreError) -> String {
  match error {
    ConcurrencyConflict(stream_id~, expected~, actual~) =>
      "Concurrency conflict on stream '\{stream_id.as_string()}': expected \{format_expected_version(expected)}, actual \{format_actual_version(actual)}"
    DuplicateEventId(stream_id~, event_id~) =>
      "Duplicate event id '\{event_id.as_string()}' on stream '\{stream_id.as_string()}'"
    CodecError(codec_error) =>
      match codec_error {
        UnknownEventType(event_type~) =>
          "Codec error: unknown event type '\{event_type.as_string()}'"
        PayloadMismatch(event_type~, expected~, actual~) =>
          "Codec error for event type '\{event_type.as_string()}': expected \{format_payload_kind(expected)} payload, got \{format_payload_kind(actual)}"
        MalformedPayload(event_type~, ..) =>
          "Codec error for event type '\{event_type.as_string()}': malformed payload"
        EncodeFailed(..) => "Codec error: encode failed"
        UpcastFailed(event_type~, ..) =>
          "Codec error for event type '\{event_type.as_string()}': upcast failed"
      }
    InvalidStream(stream_id~, ..) => "Invalid stream '\{stream_id.as_string()}'"
    StorageError(..) => "Event store storage error"
  }
}

///|
/// Extract structured log properties from `error` using typed identifiers and
/// error kinds. Raw event payloads and custom secrets are never included.
pub fn store_error_properties(
  error : @eventing.EventStoreError,
) -> Array[(String, @json.Json)] {
  let props : Array[(String, @json.Json)] = [
    (
      "eventing.error_kind",
      @json.Json::string(classify_store_error(error).as_string()),
    ),
    (
      "eventing.disposition",
      @json.Json::string(store_error_disposition(error).as_string()),
    ),
  ]
  match error {
    ConcurrencyConflict(stream_id~, expected~, actual~) => {
      props.push(
        ("eventing.stream_id", @json.Json::string(stream_id.as_string())),
      )
      props.push(
        (
          "eventing.expected_version",
          @json.Json::string(format_expected_version(expected)),
        ),
      )
      match actual {
        Some(version) =>
          props.push(
            (
              "eventing.actual_version",
              @json.Json::string(version.to_int64().to_string()),
            ),
          )
        None => ()
      }
    }
    DuplicateEventId(stream_id~, event_id~) => {
      props.push(
        ("eventing.stream_id", @json.Json::string(stream_id.as_string())),
      )
      props.push(
        ("eventing.event_id", @json.Json::string(event_id.as_string())),
      )
    }
    CodecError(codec_error) => {
      props.push(
        (
          "eventing.codec_error",
          @json.Json::string(codec_error_kind_name(codec_error)),
        ),
      )
      match codec_error {
        UnknownEventType(event_type~)
        | MalformedPayload(event_type~, ..)
        | UpcastFailed(event_type~, ..) =>
          props.push(
            ("eventing.event_type", @json.Json::string(event_type.as_string())),
          )
        PayloadMismatch(event_type~, expected~, actual~) => {
          props.push(
            ("eventing.event_type", @json.Json::string(event_type.as_string())),
          )
          props.push(
            (
              "eventing.expected_payload",
              @json.Json::string(format_payload_kind(expected)),
            ),
          )
          props.push(
            (
              "eventing.actual_payload",
              @json.Json::string(format_payload_kind(actual)),
            ),
          )
        }
        EncodeFailed(..) => ()
      }
    }
    InvalidStream(stream_id~, ..) =>
      props.push(
        ("eventing.stream_id", @json.Json::string(stream_id.as_string())),
      )
    StorageError(..) => ()
  }
  props
}
