///|
/// Enrich `logger` with `eventing.stream_id` and, when present,
/// `eventing.stream_type`.
pub fn logger_with_stream(
  logger : &@logging.Logger,
  stream_id : @eventing.StreamId,
  stream_type? : @eventing.StreamType,
) -> &@logging.Logger {
  let props : Array[(String, @json.Json)] = [
    ("eventing.stream_id", @json.Json::string(stream_id.as_string())),
  ]
  match stream_type {
    Some(value) =>
      props.push(
        ("eventing.stream_type", @json.Json::string(value.as_string())),
      )
    None => ()
  }
  @logging.with_properties(logger, props)
}

///|
/// Enrich `logger` with `eventing.projection`.
pub fn logger_with_projection(
  logger : &@logging.Logger,
  projection : @eventing.ProjectionName,
) -> &@logging.Logger {
  @logging.with_property(
    logger,
    "eventing.projection",
    @json.Json::string(projection.as_string()),
  )
}

///|
/// Extract safe structured log properties from `metadata`.
///
/// Only typed `eventing.correlation_id` and `eventing.causation_id` values are
/// returned. Custom metadata entries are omitted so secrets or PII in custom
/// headers do not leak into logs.
pub fn metadata_properties(
  metadata : @eventing.EventMetadata,
) -> Array[(String, @json.Json)] {
  let props : Array[(String, @json.Json)] = []
  match metadata.correlation_id() {
    Some(correlation_id) =>
      props.push(
        (
          "eventing.correlation_id",
          @json.Json::string(correlation_id.as_string()),
        ),
      )
    None => ()
  }
  match metadata.causation_id() {
    Some(causation_id) =>
      props.push(
        ("eventing.causation_id", @json.Json::string(causation_id.as_string())),
      )
    None => ()
  }
  props
}

///|
/// Enrich `logger` with safe correlation and causation identifiers from
/// `metadata`, omitting all custom metadata entries by default.
pub fn logger_with_metadata(
  logger : &@logging.Logger,
  metadata : @eventing.EventMetadata,
) -> &@logging.Logger {
  let props = metadata_properties(metadata)
  if props.is_empty() {
    logger
  } else {
    @logging.with_properties(logger, props)
  }
}
