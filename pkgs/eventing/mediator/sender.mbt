///|
/// Immutable result of evaluating a pure `@eventing.Decider` step without I/O.
#derive(Eq, @debug.Debug)
pub struct DeciderDecision[S, E] {
  priv state_before : S
  priv state_after : S
  priv events : ReadOnlyArray[E]
  priv is_terminal : Bool
}

///|
/// Return the state supplied to the decider before evaluating the command.
pub fn[S, E] DeciderDecision::state_before(self : DeciderDecision[S, E]) -> S {
  self.state_before
}

///|
/// Return the state folded from `state_before` and `events`.
pub fn[S, E] DeciderDecision::state_after(self : DeciderDecision[S, E]) -> S {
  self.state_after
}

///|
/// Return the immutable sequence of domain events emitted by the decider.
pub fn[S, E] DeciderDecision::events(
  self : DeciderDecision[S, E],
) -> ReadOnlyArray[E] {
  self.events
}

///|
/// Return whether `decider.is_terminal(state_after)` is true.
pub fn[S, E] DeciderDecision::is_terminal(self : DeciderDecision[S, E]) -> Bool {
  self.is_terminal
}

///|
/// Return whether the decision emitted zero events.
pub fn[S, E] DeciderDecision::is_no_op(self : DeciderDecision[S, E]) -> Bool {
  self.events.is_empty()
}

///|
/// Wrap an `@eventing.DeciderRunner[C, S, E, R]` as an async mediator `Sender`
/// that executes `StreamCommand[C]` envelopes against the target stream.
///
/// - When `metadata` is supplied, `(ctx, stream_cmd)` supplies the
///   `@eventing.EventMetadata` passed to `DeciderRunner::execute`; otherwise
///   `stream_cmd.metadata()` is used.
/// - When `publish` is supplied, committed `StoredEvent[E]` records are
///   published strictly after `DeciderRunner::execute` returns
///   `CommandOutcome::Accepted`, and never on `NoOp`, `Rejected`, or
///   `EventStoreError`.
/// - When `observer` is supplied, typed `EventingTelemetryEvent` values are
///   recorded for executed commands, store failures, and post-commit publish
///   failures.
/// - `@eventing.EventStoreError` propagates unchanged.
pub fn[Ctx, C, S, E, R] decider_sender(
  runner : @eventing.DeciderRunner[C, S, E, R],
  metadata? : (Ctx, StreamCommand[C]) -> @eventing.EventMetadata,
  publish? : EventPublisher[Ctx, E],
  observer? : @eventing_bridge.EventingObserver,
) -> @mediator_async.Sender[
  Ctx,
  StreamCommand[C],
  @eventing.CommandOutcome[S, E, R],
] {
  let obs = observer.unwrap_or(@eventing_bridge.EventingObserver::noop())
  let stream_type = runner.stream_type()
  @mediator_async.sender((ctx, stream_cmd) => {
    let stream_id = stream_cmd.stream_id()
    let effective_metadata = match metadata {
      Some(extract) => extract(ctx, stream_cmd)
      None => stream_cmd.metadata()
    }
    let outcome = runner.execute(
      stream_id,
      stream_cmd.command(),
      metadata=effective_metadata,
    ) catch {
      ConcurrencyConflict(..)
      | DuplicateEventId(..)
      | CodecError(_)
      | InvalidStream(..)
      | StorageError(..) as store_err => {
        obs.record(
          @eventing_bridge.EventingTelemetryEvent::CommandFailed(
            stream_id~,
            stream_type~,
            error_kind=@eventing_bridge.classify_store_error(store_err),
          ),
        )
        raise store_err
      }
    }
    match outcome {
      Accepted(state=_, events~) => {
        let emitted_count = @eventing_bridge.EventCount::parse(events.length()) catch {
          _ => @eventing_bridge.EventCount::zero()
        }
        obs.record(
          @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
            stream_id~,
            stream_type~,
            outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
            emitted_count~,
          ),
        )
        match publish {
          Some(publisher) =>
            publish_committed_events(publisher, ctx, stream_id, events, obs)
          None => ()
        }
        outcome
      }
      NoOp(..) => {
        obs.record(
          @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
            stream_id~,
            stream_type~,
            outcome=@eventing_bridge.CommandOutcomeKind::NoOp,
            emitted_count=@eventing_bridge.EventCount::zero(),
          ),
        )
        outcome
      }
      Rejected(..) => {
        obs.record(
          @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
            stream_id~,
            stream_type~,
            outcome=@eventing_bridge.CommandOutcomeKind::Rejected,
            emitted_count=@eventing_bridge.EventCount::zero(),
          ),
        )
        outcome
      }
    }
  })
}

///|
/// Wrap a pure `@eventing.Decider[C, S, E, R]` as a synchronous mediator
/// `Sender` that evaluates `(state, command)` into
/// `Result[DeciderDecision[S, E], R]` without I/O or async scheduling.
pub fn[Ctx, C, S, E, R] decider_step_sender(
  decider : @eventing.Decider[C, S, E, R],
) -> @lander_mediator.Sender[Ctx, (S, C), Result[DeciderDecision[S, E], R]] {
  @lander_mediator.sender((_, input) => {
    let (state_before, command) = input
    match decider.decide(command, state_before) {
      Ok(events) => {
        let state_after = decider.fold_from(state_before, events)
        let is_terminal = decider.is_terminal(state_after)
        Ok({ state_before, state_after, events, is_terminal, })
      }
      Err(rejection) => Err(rejection)
    }
  })
}

///|
/// Publish each `@eventing.StoredEvent[E]` in `events` to the synchronous
/// mediator `topic` in array order.
pub fn[Ctx, E] publish_events_sync(
  topic : @lander_mediator.Topic[Ctx, @eventing.StoredEvent[E]],
  ctx : Ctx,
  events : ReadOnlyArray[@eventing.StoredEvent[E]],
) -> Unit raise {
  for stored in events {
    topic.publish(ctx, stored)
  }
}
