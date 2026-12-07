///|
/// Typed outcome kind of a decider command execution.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum CommandOutcomeKind {
  /// The command emitted one or more events that were committed.
  Accepted
  /// The command succeeded without emitting new events.
  NoOp
  /// The decider rejected the command with a domain rejection.
  Rejected
}

///|
pub extend CommandOutcomeKind with Eq::{equal, not_equal}

///|
pub extend CommandOutcomeKind with Hash::{hash, hash_combine}

///|
pub extend CommandOutcomeKind with @debug.Debug::{to_repr}

///|
/// Return the stable snake-case name of `self`.
pub fn CommandOutcomeKind::as_string(self : CommandOutcomeKind) -> String {
  match self {
    Accepted => "accepted"
    NoOp => "no_op"
    Rejected => "rejected"
  }
}

///|
pub impl Show for CommandOutcomeKind with fn output(self, logger) {
  logger.write_string(self.as_string())
}

///|
pub extend CommandOutcomeKind with Show::{to_string}

///|
/// Reason a catch-up projection worker stopped.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum ProjectionStopReason {
  /// The worker stopped after a normal stop request.
  GracefulStop
  /// The worker stopped because of a terminal event store failure.
  Failed(EventStoreErrorKind)
  /// The worker stopped because its surrounding task was cancelled.
  Cancelled
}

///|
pub extend ProjectionStopReason with Eq::{equal, not_equal}

///|
pub extend ProjectionStopReason with Hash::{hash, hash_combine}

///|
pub extend ProjectionStopReason with @debug.Debug::{to_repr}

///|
/// Return the stable snake-case label for `self`.
pub fn ProjectionStopReason::as_string(self : ProjectionStopReason) -> String {
  match self {
    GracefulStop => "graceful_stop"
    Failed(kind) => "failed:\{kind.as_string()}"
    Cancelled => "cancelled"
  }
}

///|
pub impl Show for ProjectionStopReason with fn output(self, logger) {
  logger.write_string(self.as_string())
}

///|
pub extend ProjectionStopReason with Show::{to_string}

///|
/// Typed telemetry event emitted by Moon-Lander eventing bridges.
#derive(Eq, @debug.Debug)
pub(all) enum EventingTelemetryEvent {
  /// A decider command finished execution.
  CommandExecuted(
    stream_id~ : @eventing.StreamId,
    stream_type~ : @eventing.StreamType?,
    outcome~ : CommandOutcomeKind,
    emitted_count~ : Int32,
  )
  /// A decider command failed with an event store error.
  CommandFailed(
    stream_id~ : @eventing.StreamId,
    stream_type~ : @eventing.StreamType?,
    error_kind~ : EventStoreErrorKind,
  )
  /// Post-commit publication failed after events were stored.
  PostCommitPublishFailed(
    stream_id~ : @eventing.StreamId,
    committed_count~ : Int32,
    failed_event_index~ : Int32,
  )
  /// A projection catch-up batch completed.
  BatchProcessed(
    projection~ : @eventing.ProjectionName,
    events_processed~ : Int32,
    last_position~ : @eventing.GlobalPosition?,
  )
  /// A projection catch-up batch failed.
  BatchFailed(
    projection~ : @eventing.ProjectionName,
    error_kind~ : EventStoreErrorKind,
    consecutive_failures~ : AttemptCount,
  )
  /// A projection worker stopped.
  ProjectionStopped(
    projection~ : @eventing.ProjectionName,
    reason~ : ProjectionStopReason,
  )
}

///|
pub extend EventingTelemetryEvent with Eq::{equal, not_equal}

///|
pub extend EventingTelemetryEvent with @debug.Debug::{to_repr}

///|
/// Immutable observer that records typed `EventingTelemetryEvent` values.
pub struct EventingObserver {
  priv on_event : (EventingTelemetryEvent) -> Unit
}

///|
/// Construct an observer that ignores every telemetry event.
pub fn EventingObserver::noop() -> EventingObserver {
  { on_event: _ => (), }
}

///|
/// Construct an observer backed by `on_event`.
pub fn EventingObserver::new(
  on_event : (EventingTelemetryEvent) -> Unit,
) -> EventingObserver {
  { on_event, }
}

///|
/// Deliver `event` to `self`.
pub fn EventingObserver::record(
  self : EventingObserver,
  event : EventingTelemetryEvent,
) -> Unit {
  (self.on_event)(event)
}

///|
/// Return a new observer that delivers each event to `self` and then to
/// `other` in order, without mutating either original observer.
pub fn EventingObserver::combine(
  self : EventingObserver,
  other : EventingObserver,
) -> EventingObserver {
  {
    on_event: event => {
      (self.on_event)(event)
      (other.on_event)(event)
    },
  }
}

///|
/// Construct an observer that writes structured entries to `logger`:
/// `Debug` or `Information` for normal outcomes, `Warning` for retryable
/// failures, and `Error` for terminal failures.
pub fn EventingObserver::from_logger(
  logger : &@logging.Logger,
) -> EventingObserver {
  EventingObserver::new(event => {
    match event {
      CommandExecuted(stream_id~, stream_type~, outcome~, emitted_count~) => {
        let scoped = logger_with_stream(logger, stream_id, stream_type?)
        let level : @logging.Level = match outcome {
          Accepted => Information
          NoOp | Rejected => Debug
        }
        scoped.write(
          level,
          "Eventing command executed with outcome {outcome} ({emitted_count} events)",
          [
            @json.Json::string(outcome.as_string()),
            @json.Json::number(emitted_count.to_double()),
          ],
        )
      }
      CommandFailed(stream_id~, stream_type~, error_kind~) => {
        let scoped = logger_with_stream(logger, stream_id, stream_type?)
        let level : @logging.Level = match error_kind {
          ConcurrencyConflict => Warning
          DuplicateEventId | Codec | InvalidStream | Storage => Error
        }
        scoped.write(level, "Eventing command failed with {error_kind}", [
          @json.Json::string(error_kind.as_string()),
        ])
      }
      PostCommitPublishFailed(stream_id~, committed_count~, failed_event_index~) => {
        let scoped = logger_with_stream(logger, stream_id)
        scoped.error(
          "Eventing post-commit publish failed at index {failed_event_index} after committing {committed_count} events",
          [
            @json.Json::number(failed_event_index.to_double()),
            @json.Json::number(committed_count.to_double()),
          ],
        )
      }
      BatchProcessed(projection~, events_processed~, last_position~) => {
        let scoped = logger_with_projection(logger, projection)
        let level : @logging.Level = if events_processed > 0 {
          Information
        } else {
          Debug
        }
        match last_position {
          Some(position) =>
            scoped.write(
              level,
              "Eventing projection batch processed {events_processed} events at position {last_position}",
              [
                @json.Json::number(events_processed.to_double()),
                @json.Json::string(position.to_int64().to_string()),
              ],
            )
          None =>
            scoped.write(
              level,
              "Eventing projection batch processed {events_processed} events",
              [@json.Json::number(events_processed.to_double())],
            )
        }
      }
      BatchFailed(projection~, error_kind~, consecutive_failures~) => {
        let scoped = logger_with_projection(logger, projection)
        scoped.warn(
          "Eventing projection batch failed with {error_kind} on consecutive failure {consecutive_failures}",
          [
            @json.Json::string(error_kind.as_string()),
            @json.Json::number(consecutive_failures.to_int().to_double()),
          ],
        )
      }
      ProjectionStopped(projection~, reason~) => {
        let scoped = logger_with_projection(logger, projection)
        match reason {
          GracefulStop | Cancelled =>
            scoped.info("Eventing projection stopped ({stop_reason})", [
              @json.Json::string(reason.as_string()),
            ])
          Failed(error_kind) =>
            scoped.error(
              "Eventing projection stopped after terminal failure {error_kind} ({stop_reason})",
              [
                @json.Json::string(error_kind.as_string()),
                @json.Json::string(reason.as_string()),
              ],
            )
        }
      }
    }
  })
}
