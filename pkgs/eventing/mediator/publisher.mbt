///|
/// How a post-commit `EventPublisher` dispatches handlers on its mediator topic.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum DispatchMode {
  /// Run topic handlers one at a time in add order via `Topic::publish`.
  Sequential
  /// Run topic handlers concurrently via `Topic::publish_concurrent`.
  Concurrent
}

///|
pub extend DispatchMode with Eq::{equal, not_equal}

///|
pub extend DispatchMode with Hash::{hash, hash_combine}

///|
pub extend DispatchMode with @debug.Debug::{to_repr}

///|
/// How `decider_sender` responds when post-commit topic publication fails
/// after events are already persisted to the event store.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum PublishFailurePolicy {
  /// Record telemetry and raise `MediatorBridgeError::PostCommitPublishFailed`.
  PropagateError
  /// Record telemetry and continue, returning `CommandOutcome::Accepted`.
  RecordAndContinue
}

///|
pub extend PublishFailurePolicy with Eq::{equal, not_equal}

///|
pub extend PublishFailurePolicy with Hash::{hash, hash_combine}

///|
pub extend PublishFailurePolicy with @debug.Debug::{to_repr}

///|
/// Failure raised by the eventing mediator bridge.
pub suberror MediatorBridgeError {
  /// Persistence succeeded, but post-commit topic publication failed.
  ///
  /// `failure` carries the validated committed batch count (`>= 1`) and
  /// zero-based index of the first event whose publication failed.
  PostCommitPublishFailed(
    stream_id~ : @eventing.StreamId,
    failure~ : @eventing_bridge.PublishFailurePosition,
    last_version~ : @eventing.StreamVersion,
    cause~ : Error,
  )
}

///|
/// Return a human-readable description of `self` using only typed stream
/// identifiers, versions, and validated failure positions. Wrapped `cause`
/// text is never formatted so untrusted error strings or secrets cannot leak.
pub fn MediatorBridgeError::message(self : MediatorBridgeError) -> String {
  let PostCommitPublishFailed(stream_id~, failure~, last_version~, cause=_) = self
  "Post-commit event publish failed on stream '\{stream_id.as_string()}' at event index \{failure.failed_event_index()} after committing \{failure.committed_count()} events (last version \{last_version.to_int64()})"
}

///|
priv enum PublisherMode[Ctx, E] {
  PerEvent(@mediator_async.Topic[Ctx, @eventing.StoredEvent[E]])
  Batch(@mediator_async.Topic[Ctx, ReadOnlyArray[@eventing.StoredEvent[E]]])
}

///|
/// Immutable configuration for publishing committed `@eventing.StoredEvent[E]`
/// records to an async mediator topic strictly after persistence succeeds.
pub struct EventPublisher[Ctx, E] {
  priv mode : PublisherMode[Ctx, E]
  priv dispatch : DispatchMode
  priv on_failure : PublishFailurePolicy
}

///|
/// Construct an `EventPublisher` that publishes each committed `StoredEvent[E]`
/// to `topic` in stream order.
///
/// Defaults to `DispatchMode::Sequential` and
/// `PublishFailurePolicy::PropagateError`.
pub fn[Ctx, E] EventPublisher::per_event(
  topic : @mediator_async.Topic[Ctx, @eventing.StoredEvent[E]],
  dispatch? : DispatchMode,
  on_failure? : PublishFailurePolicy,
) -> EventPublisher[Ctx, E] {
  {
    mode: PerEvent(topic),
    dispatch: dispatch.unwrap_or(DispatchMode::Sequential),
    on_failure: on_failure.unwrap_or(PublishFailurePolicy::PropagateError),
  }
}

///|
/// Construct an `EventPublisher` that publishes the full committed
/// `ReadOnlyArray[StoredEvent[E]]` batch to `topic` in a single publish call.
///
/// Defaults to `DispatchMode::Sequential` and
/// `PublishFailurePolicy::PropagateError`.
pub fn[Ctx, E] EventPublisher::batch(
  topic : @mediator_async.Topic[Ctx, ReadOnlyArray[@eventing.StoredEvent[E]]],
  dispatch? : DispatchMode,
  on_failure? : PublishFailurePolicy,
) -> EventPublisher[Ctx, E] {
  {
    mode: Batch(topic),
    dispatch: dispatch.unwrap_or(DispatchMode::Sequential),
    on_failure: on_failure.unwrap_or(PublishFailurePolicy::PropagateError),
  }
}

///|
/// Return the `DispatchMode` configured on `self`.
pub fn[Ctx, E] EventPublisher::dispatch_mode(
  self : EventPublisher[Ctx, E],
) -> DispatchMode {
  self.dispatch
}

///|
/// Return the `PublishFailurePolicy` configured on `self`.
pub fn[Ctx, E] EventPublisher::failure_policy(
  self : EventPublisher[Ctx, E],
) -> PublishFailurePolicy {
  self.on_failure
}

///|
async fn[Ctx, Ev] dispatch_topic(
  topic : @mediator_async.Topic[Ctx, Ev],
  dispatch : DispatchMode,
  ctx : Ctx,
  event : Ev,
) -> Unit {
  match dispatch {
    Sequential => topic.publish(ctx, event)
    Concurrent => topic.publish_concurrent(ctx, event)
  }
}

///|
fn handle_publish_failure(
  stream_id : @eventing.StreamId,
  committed_count : Int32,
  failed_event_index : Int32,
  last_version : @eventing.StreamVersion,
  cause : Error,
  on_failure : PublishFailurePolicy,
  observer : @eventing_bridge.EventingObserver,
) -> Unit raise {
  let failure = @eventing_bridge.PublishFailurePosition::parse(
    committed_count~,
    failed_event_index~,
  )
  observer.record(
    @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
      stream_id~,
      failure~,
    ),
  )
  match on_failure {
    PropagateError =>
      raise MediatorBridgeError::PostCommitPublishFailed(
        stream_id~,
        failure~,
        last_version~,
        cause~,
      )
    RecordAndContinue => ()
  }
}

///|
async fn[Ctx, E] publish_committed_events(
  publisher : EventPublisher[Ctx, E],
  ctx : Ctx,
  stream_id : @eventing.StreamId,
  events : ReadOnlyArray[@eventing.StoredEvent[E]],
  observer : @eventing_bridge.EventingObserver,
) -> Unit {
  guard !events.is_empty() else { return }
  let committed_count = events.length()
  let last_version = events[committed_count - 1].stream_version()
  match publisher.mode {
    PerEvent(topic) =>
      for index, stored in events {
        dispatch_topic(topic, publisher.dispatch, ctx, stored) catch {
          cause =>
            handle_publish_failure(
              stream_id,
              committed_count,
              index,
              last_version,
              cause,
              publisher.on_failure,
              observer,
            )
        }
      }
    Batch(topic) =>
      dispatch_topic(topic, publisher.dispatch, ctx, events) catch {
        cause =>
          handle_publish_failure(
            stream_id,
            committed_count,
            0,
            last_version,
            cause,
            publisher.on_failure,
            observer,
          )
      }
  }
}
