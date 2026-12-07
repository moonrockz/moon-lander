///|
/// Derive causal `@eventing.EventMetadata` for a command triggered by `stored`:
/// carry forward `correlation_id`, set `causation_id` from `stored.event_id()`,
/// and omit custom metadata entries by default so arbitrary headers do not
/// leak across reactive boundaries.
fn[E] causal_metadata(
  stored : @eventing.StoredEvent[E],
) -> @eventing.EventMetadata raise @eventing.CausationIdError {
  let causation_id = @eventing.CausationId(stored.event_id().as_string())
  match stored.metadata().correlation_id() {
    Some(correlation_id) =>
      @eventing.EventMetadata(correlation_id~, causation_id~)
    None => @eventing.EventMetadata(causation_id~)
  }
}

///|
/// Adapt an `@eventing.Reactor[E, C]` into an async mediator topic handler.
///
/// For each incoming `@eventing.StoredEvent[E]`:
/// - Runs `reactor.react(stored.data())`.
/// - When zero commands are emitted, returns without invoking `route` or
///   `sender`.
/// - Otherwise derives causal metadata carrying forward
///   `stored.metadata().correlation_id()` and setting `causation_id` from
///   `stored.event_id()`, wraps each command in a `StreamCommand[C]` targeted
///   via `route`, and dispatches each command to `sender` in emitted order.
pub fn[Ctx, E, C, Res] reactor_topic_handler(
  reactor : @eventing.Reactor[E, C],
  route~ : (C) -> @eventing.StreamId,
  sender~ : @mediator_async.Sender[Ctx, StreamCommand[C], Res],
) -> async (Ctx, @eventing.StoredEvent[E]) -> Unit {
  (ctx, stored) => {
    let commands = reactor.react(stored.data())
    if commands.is_empty() {
      return
    }
    let metadata = causal_metadata(stored)
    for command in commands {
      let stream_cmd = StreamCommand::new(
        stream_id=route(command),
        command~,
        metadata~,
      )
      ignore(sender.send(ctx, stream_cmd))
    }
  }
}
