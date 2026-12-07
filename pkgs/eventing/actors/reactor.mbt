///|
fn[E] causal_metadata_for(
  stored : @eventing.StoredEvent[E],
) -> @eventing.EventMetadata {
  let correlation_id = stored.metadata().correlation_id()
  let causation_id : @eventing.CausationId? = Some(
    @eventing.CausationId(stored.event_id().as_string()),
  ) catch {
    _ => None
  }
  @eventing.EventMetadata(correlation_id?, causation_id?)
}

///|
/// Adapt a pure `@eventing.Reactor[E, C]` into an `@eventing.ProjectionHandler[E]`
/// that forwards every emitted command to `dispatch` in event and emission
/// order.
///
/// Each dispatched command receives `EventMetadata` carrying forward the
/// triggering event's `CorrelationId` (when present) and setting `CausationId`
/// from `StoredEvent::event_id`. Events that produce zero commands do not
/// invoke `dispatch`.
pub fn[E, C] reactor_projection_handler(
  reactor : @eventing.Reactor[E, C],
  dispatch : async (C, @eventing.EventMetadata) -> Unit raise @eventing.EventStoreError,
) -> @eventing.ProjectionHandler[E] {
  @eventing.ProjectionHandler(batch => {
    for stored in batch {
      let emitted = reactor.react(stored.data())
      if emitted.is_empty() {
        continue
      }
      let metadata = causal_metadata_for(stored)
      for command in emitted {
        dispatch(command, metadata)
      }
    }
  })
}

///|
/// Adapt a pure `@eventing.Reactor[E, C]` into an `@eventing.ProjectionHandler[E]`
/// that sends mapped messages for every emitted command to an actor `Subject`.
///
/// Propagates `CorrelationId` and sets `CausationId` from
/// `StoredEvent::event_id` before calling `map_message`. Raises
/// `@eventing.EventStoreError::StorageError` if `subject.send` fails (for
/// example when the target actor or destination is closed).
pub fn[E, C, M] reactor_subject_projection_handler(
  reactor : @eventing.Reactor[E, C],
  subject : @actors_rt.Subject[M],
  map_message : (C, @eventing.EventMetadata) -> M,
) -> @eventing.ProjectionHandler[E] {
  reactor_projection_handler(reactor, (command, metadata) => {
    subject.send(map_message(command, metadata)) catch {
      err =>
        raise @eventing.EventStoreError::StorageError(
          reason="reactor target subject failed: \{err}",
        )
    }
  })
}
