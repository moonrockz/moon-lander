///|
/// Message protocol processed sequentially by a single-writer `DeciderActor`.
pub(all) enum DeciderMessage[C, S, E, R] {
  /// Execute `command` with `metadata` against the stream and deliver the
  /// resulting `CommandOutcome` or `EventStoreError` to `reply`.
  Execute(
    command~ : C,
    metadata~ : @eventing.EventMetadata,
    reply~ : @actors_rt.Reply[
      Result[@eventing.CommandOutcome[S, E, R], @eventing.EventStoreError],
    ],
  )
  /// Return the current warm in-memory state to `reply` without reading the
  /// event store.
  QueryState(reply~ : @actors_rt.Reply[S])
  /// Stop the actor cleanly after processing earlier queued messages.
  Stop
}

///|
/// Behavior of a `DeciderActor` when a committed command moves state into a
/// terminal state (`Decider::is_terminal(state) == true`).
#derive(Eq, Hash, @debug.Debug)
pub(all) enum TerminalBehavior {
  /// Keep the actor alive after reaching a terminal state.
  KeepAlive
  /// Deliver the command reply first and then stop the actor cleanly.
  StopAfterReply
}

///|
pub extend TerminalBehavior with Eq::{equal, not_equal}

///|
pub extend TerminalBehavior with Hash::{hash, hash_combine}

///|
pub extend TerminalBehavior with @debug.Debug::{to_repr}

///|
/// Optional post-commit destination that receives each committed
/// `StoredEvent[E]` in stream order after `EventStore::append` succeeds.
pub(all) enum EventFanOut[E] {
  /// Publish each committed event to an actor `Topic`.
  Topic(@actors_rt.Topic[@eventing.StoredEvent[E]])
  /// Send each committed event to an actor `Subject`.
  Subject(@actors_rt.Subject[@eventing.StoredEvent[E]])
}

///|
priv struct SnapshotWriter {
  save_fn : async (@eventing.Snapshot) -> Unit raise @eventing.EventStoreError
  clock : @eventing.Clock
}

///|
/// Snapshot read and optional write configuration for a `DeciderActor`.
///
/// `moonrockz/eventing@0.1.0` keeps the load and save hooks on
/// `@eventing.SnapshotConfig` package-private, so this bridge type wraps the
/// public `@eventing.SnapshotStore`, `@eventing.SnapshotCodec[S]`,
/// `@eventing.Clock`, and `@eventing.SnapshotPolicy` contracts directly to
/// support startup restore, conflict re-hydration, and post-commit snapshot
/// persistence.
pub struct SnapshotConfig[S] {
  priv load_fn : async (@eventing.StreamId) -> @eventing.Snapshot? raise @eventing.EventStoreError
  priv codec : @eventing.SnapshotCodec[S]
  priv policy : @eventing.SnapshotPolicy
  priv writer : SnapshotWriter?
}

///|
/// Construct a `SnapshotConfig[S]` that restores snapshots from `store` and
/// persists new snapshots according to `policy` (default
/// `SnapshotPolicy::never()`) stamped with `clock`.
pub fn[S, SS : @eventing.SnapshotStore] SnapshotConfig::new(
  store~ : SS,
  codec~ : @eventing.SnapshotCodec[S],
  clock~ : @eventing.Clock,
  policy~ : @eventing.SnapshotPolicy = @eventing.SnapshotPolicy::never(),
) -> SnapshotConfig[S] {
  {
    load_fn: stream_id => store.load(stream_id),
    codec,
    policy,
    writer: Some({ save_fn: snapshot => store.save(snapshot), clock, }),
  }
}

///|
/// Construct a read-only `SnapshotConfig[S]` that restores existing snapshots
/// from `store` during hydration without persisting new snapshots.
pub fn[S, SS : @eventing.SnapshotStore] SnapshotConfig::read_only(
  store~ : SS,
  codec~ : @eventing.SnapshotCodec[S],
) -> SnapshotConfig[S] {
  {
    load_fn: stream_id => store.load(stream_id),
    codec,
    policy: @eventing.SnapshotPolicy::never(),
    writer: None,
  }
}

///|
/// Return the `SnapshotPolicy` governing automatic snapshot persistence.
pub fn[S] SnapshotConfig::policy(
  self : SnapshotConfig[S],
) -> @eventing.SnapshotPolicy {
  self.policy
}

///|
async fn[S] SnapshotConfig::try_restore(
  self : SnapshotConfig[S],
  stream_id : @eventing.StreamId,
) -> (S, @eventing.StreamVersion)? raise @eventing.EventStoreError {
  match (self.load_fn)(stream_id) {
    None => None
    Some(snapshot) => {
      if snapshot.stream_id() != stream_id {
        return None
      }
      let decoded = self.codec.decode_snapshot(snapshot) catch { _ => None }
      match decoded {
        Some(state) => Some((state, snapshot.stream_version()))
        None => None
      }
    }
  }
}

///|
async fn[S] SnapshotConfig::maybe_save(
  self : SnapshotConfig[S],
  stream_id : @eventing.StreamId,
  previous_snapshot_version : @eventing.StreamVersion?,
  new_version : @eventing.StreamVersion,
  state : S,
) -> Bool raise @eventing.EventStoreError {
  guard self.writer is Some(writer) else { return false }
  guard self.policy.should_snapshot(previous_snapshot_version~, new_version~) else {
    return false
  }
  let snapshot = self.codec.encode_snapshot(
    stream_id~,
    stream_version=new_version,
    state~,
    recorded_at=writer.clock.now(),
  ) catch {
    err => raise @eventing.EventStoreError::CodecError(err)
  }
  (writer.save_fn)(snapshot)
  true
}

///|
priv struct HydratedState[S] {
  state : S
  version : @eventing.StreamVersion?
  last_snapshot_version : @eventing.StreamVersion?
}

///|
priv struct DeciderConfig[C, S, E, R] {
  stream_id : @eventing.StreamId
  append_fn : async (
    @eventing.StreamId,
    @eventing.ExpectedVersion,
    ReadOnlyArray[@eventing.ProposedEvent],
    @eventing.StreamType?,
  ) -> @eventing.AppendResult raise @eventing.EventStoreError
  read_stream_fn : async (@eventing.StreamId, @eventing.ReadStreamOptions) -> ReadOnlyArray[
    @eventing.StoredEvent[@eventing.Payload],
  ] raise @eventing.EventStoreError
  decider : @eventing.Decider[C, S, E, R]
  codec : @eventing.EventCodec[E]
  id_generator : @eventing.IdGenerator
  stream_type : @eventing.StreamType?
  read_batch_size : @eventing.BatchSize?
  retry_policy : @eventing.RetryPolicy
  snapshots : SnapshotConfig[S]?
  terminal_behavior : TerminalBehavior
  fan_out : EventFanOut[E]?
  observer : @eventing_bridge.EventingObserver
}

///|
fn[C, S, E, R, ES : @eventing.EventStore] DeciderConfig::new(
  stream_id : @eventing.StreamId,
  store : ES,
  decider : @eventing.Decider[C, S, E, R],
  codec : @eventing.EventCodec[E],
  id_generator : @eventing.IdGenerator,
  upcaster : @eventing.Upcaster?,
  stream_type : @eventing.StreamType?,
  read_batch_size : @eventing.BatchSize?,
  retry_policy : @eventing.RetryPolicy,
  snapshots : SnapshotConfig[S]?,
  terminal_behavior : TerminalBehavior,
  fan_out : EventFanOut[E]?,
  observer : @eventing_bridge.EventingObserver,
) -> DeciderConfig[C, S, E, R] {
  let effective_codec = match upcaster {
    Some(u) => codec.with_upcaster(u)
    None => codec
  }
  {
    stream_id,
    append_fn: (id, expected, events, category) => {
      store.append(id, expected, events, stream_type=category)
    },
    read_stream_fn: (id, options) => store.read_stream(id, options~),
    decider,
    codec: effective_codec,
    id_generator,
    stream_type,
    read_batch_size,
    retry_policy,
    snapshots,
    terminal_behavior,
    fan_out,
    observer,
  }
}

///|
fn saturating_event_count(count : Int32) -> @eventing_bridge.EventCount {
  if count <= 0 {
    @eventing_bridge.EventCount::zero()
  } else {
    @eventing_bridge.EventCount::parse(count) catch {
      _ => @eventing_bridge.EventCount::zero()
    }
  }
}

///|
async fn[C, S, E, R] DeciderConfig::hydrate(
  self : DeciderConfig[C, S, E, R],
) -> HydratedState[S] raise @eventing.EventStoreError {
  let mut state = self.decider.initial()
  let mut last_version : @eventing.StreamVersion? = None
  let mut loaded_snapshot_version : @eventing.StreamVersion? = None
  let mut next_from : @eventing.StreamVersion? = None
  let mut skip_read = false
  match self.snapshots {
    Some(snap_cfg) =>
      match snap_cfg.try_restore(self.stream_id) {
        Some((snap_state, snap_version)) => {
          state = snap_state
          last_version = Some(snap_version)
          loaded_snapshot_version = Some(snap_version)
          try {
            next_from = Some(snap_version.next())
          } catch {
            @eventing.OverflowError::MaxValueExceeded(_) => skip_read = true
          }
        }
        None => ()
      }
    None => ()
  }
  if !skip_read {
    match self.read_batch_size {
      None => {
        let options = @eventing.ReadStreamOptions::default().with_from_version(
          next_from,
        )
        let raw_events = (self.read_stream_fn)(self.stream_id, options)
        for raw in raw_events {
          let decoded = self.codec.decode_stored(raw) catch {
            err => raise @eventing.EventStoreError::CodecError(err)
          }
          state = self.decider.evolve(state, decoded.data())
          last_version = Some(decoded.stream_version())
        }
      }
      Some(bs) => {
        let page_limit = bs.to_int()
        let mut cursor = next_from
        for ;; {
          let options = @eventing.ReadStreamOptions::default()
            .with_from_version(cursor)
            .with_batch_size(Some(bs))
          let page = (self.read_stream_fn)(self.stream_id, options)
          if page.is_empty() {
            break
          }
          for raw in page {
            let decoded = self.codec.decode_stored(raw) catch {
              err => raise @eventing.EventStoreError::CodecError(err)
            }
            state = self.decider.evolve(state, decoded.data())
            last_version = Some(decoded.stream_version())
          }
          if page.length() < page_limit {
            break
          }
          let page_last = page[page.length() - 1].stream_version()
          try {
            cursor = Some(page_last.next())
          } catch {
            @eventing.OverflowError::MaxValueExceeded(_) => break
          }
        }
      }
    }
  }
  {
    state,
    version: last_version,
    last_snapshot_version: loaded_snapshot_version,
  }
}

///|
async fn[C, S, E, R] DeciderConfig::publish_fan_out(
  self : DeciderConfig[C, S, E, R],
  stored_events : ReadOnlyArray[@eventing.StoredEvent[E]],
) -> Unit {
  guard self.fan_out is Some(target) else { return }
  let committed_count = stored_events.length()
  for i in 0..<committed_count {
    let event = stored_events[i]
    let failed = try {
      match target {
        Topic(topic) => topic.publish(event)
        Subject(subject) => subject.send(event)
      }
      false
    } catch {
      _ => true
    }
    if failed {
      let failure = @eventing_bridge.PublishFailurePosition::parse(
        committed_count~,
        failed_event_index=i,
      ) catch {
        _ => break
      }
      self.observer.record(
        @eventing_bridge.EventingTelemetryEvent::PostCommitPublishFailed(
          stream_id=self.stream_id,
          failure~,
        ),
      )
      break
    }
  }
}

///|
async fn[C, S, E, R] DeciderConfig::execute(
  self : DeciderConfig[C, S, E, R],
  current : HydratedState[S],
  command : C,
  metadata : @eventing.EventMetadata,
) -> (
  HydratedState[S],
  Result[@eventing.CommandOutcome[S, E, R], @eventing.EventStoreError],
  Bool,
) {
  let max_attempts = self.retry_policy.max_attempts()
  let mut hydrated = current
  for attempt in 1..<=max_attempts {
    match self.decider.decide(command, hydrated.state) {
      Err(rejection) => {
        self.observer.record(
          @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
            stream_id=self.stream_id,
            stream_type=self.stream_type,
            outcome=@eventing_bridge.CommandOutcomeKind::Rejected,
            emitted_count=@eventing_bridge.EventCount::zero(),
          ),
        )
        return (
          hydrated,
          Ok(@eventing.CommandOutcome::Rejected(rejection~)),
          false,
        )
      }
      Ok(emitted) => {
        if emitted.is_empty() {
          self.observer.record(
            @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
              stream_id=self.stream_id,
              stream_type=self.stream_type,
              outcome=@eventing_bridge.CommandOutcomeKind::NoOp,
              emitted_count=@eventing_bridge.EventCount::zero(),
            ),
          )
          return (
            hydrated,
            Ok(@eventing.CommandOutcome::NoOp(state=hydrated.state)),
            false,
          )
        }
        let proposed : Array[@eventing.ProposedEvent] = Array(
          capacity=emitted.length(),
        )
        let encode_err : Ref[@eventing.EventStoreError?] = Ref(None)
        for event in emitted {
          let encoded = self.codec.encode(event) catch {
            err => {
              encode_err.val = Some(@eventing.EventStoreError::CodecError(err))
              break
            }
          }
          let event_id = self.id_generator.next()
          proposed.push(encoded.to_proposed_event(event_id~, metadata~))
        }
        if encode_err.val is Some(err) {
          self.observer.record(
            @eventing_bridge.EventingTelemetryEvent::CommandFailed(
              stream_id=self.stream_id,
              stream_type=self.stream_type,
              error_kind=@eventing_bridge.classify_store_error(err),
            ),
          )
          return (hydrated, Err(err), false)
        }
        let expected = match hydrated.version {
          None => @eventing.ExpectedVersion::NoStream
          Some(version) => @eventing.ExpectedVersion::Exact(version)
        }
        let append_outcome : Result[
          @eventing.AppendResult,
          @eventing.EventStoreError,
        ] = Ok(
          (self.append_fn)(
            self.stream_id,
            expected,
            ReadOnlyArray::makei(proposed.length(), i => proposed[i]),
            self.stream_type,
          ),
        ) catch {
          err => Err(err)
        }
        match append_outcome {
          Err(@eventing.EventStoreError::ConcurrencyConflict(..) as conflict) => {
            let rehydrated : Result[HydratedState[S], @eventing.EventStoreError] = Ok(
              self.hydrate(),
            ) catch {
              err => Err(err)
            }
            match rehydrated {
              Ok(synced) => {
                hydrated = synced
                if attempt < max_attempts {
                  continue
                }
                self.observer.record(
                  @eventing_bridge.EventingTelemetryEvent::CommandFailed(
                    stream_id=self.stream_id,
                    stream_type=self.stream_type,
                    error_kind=@eventing_bridge.classify_store_error(conflict),
                  ),
                )
                return (hydrated, Err(conflict), false)
              }
              Err(rehydrate_err) => {
                self.observer.record(
                  @eventing_bridge.EventingTelemetryEvent::CommandFailed(
                    stream_id=self.stream_id,
                    stream_type=self.stream_type,
                    error_kind=@eventing_bridge.classify_store_error(
                      rehydrate_err,
                    ),
                  ),
                )
                return (hydrated, Err(rehydrate_err), false)
              }
            }
          }
          Err(err) => {
            self.observer.record(
              @eventing_bridge.EventingTelemetryEvent::CommandFailed(
                stream_id=self.stream_id,
                stream_type=self.stream_type,
                error_kind=@eventing_bridge.classify_store_error(err),
              ),
            )
            return (hydrated, Err(err), false)
          }
          Ok(append_result) => {
            let new_state = self.decider.fold_from(hydrated.state, emitted)
            let recorded = append_result.recorded_events()
            let new_version = match append_result.next_expected_version() {
              Some(version) => Some(version)
              None =>
                if recorded.is_empty() {
                  hydrated.version
                } else {
                  Some(recorded[recorded.length() - 1].stream_version())
                }
            }
            let stored_events_outcome : Result[
              ReadOnlyArray[@eventing.StoredEvent[E]],
              @eventing.EventStoreError,
            ] = if recorded.length() == emitted.length() {
              Ok(
                ReadOnlyArray::makei(recorded.length(), i => {
                  recorded[i].map_data(_ => emitted[i])
                }),
              )
            } else {
              let decoded_arr : Array[@eventing.StoredEvent[E]] = Array(
                capacity=recorded.length(),
              )
              let mut decode_failed : @eventing.EventStoreError? = None
              for raw in recorded {
                let decoded = self.codec.decode_stored(raw) catch {
                  err => {
                    decode_failed = Some(
                      @eventing.EventStoreError::CodecError(err),
                    )
                    break
                  }
                }
                decoded_arr.push(decoded)
              }
              match decode_failed {
                Some(err) => Err(err)
                None =>
                  Ok(
                    ReadOnlyArray::makei(decoded_arr.length(), i => {
                      decoded_arr[i]
                    }),
                  )
              }
            }
            let mut next_hydrated : HydratedState[S] = {
              state: new_state,
              version: new_version,
              last_snapshot_version: hydrated.last_snapshot_version,
            }
            let stored_events = match stored_events_outcome {
              Ok(events) => events
              Err(err) => {
                self.observer.record(
                  @eventing_bridge.EventingTelemetryEvent::CommandFailed(
                    stream_id=self.stream_id,
                    stream_type=self.stream_type,
                    error_kind=@eventing_bridge.classify_store_error(err),
                  ),
                )
                return (next_hydrated, Err(err), false)
              }
            }
            let should_stop = self.terminal_behavior ==
              TerminalBehavior::StopAfterReply &&
              self.decider.is_terminal(new_state)
            self.publish_fan_out(stored_events)
            match (self.snapshots, new_version) {
              (Some(snap_cfg), Some(version)) => {
                let saved : Result[Bool, @eventing.EventStoreError] = Ok(
                  snap_cfg.maybe_save(
                    self.stream_id,
                    hydrated.last_snapshot_version,
                    version,
                    new_state,
                  ),
                ) catch {
                  err => Err(err)
                }
                match saved {
                  Ok(true) =>
                    next_hydrated = {
                      ..next_hydrated,
                      last_snapshot_version: Some(version),
                    }
                  Ok(false) => ()
                  Err(err) => {
                    self.observer.record(
                      @eventing_bridge.EventingTelemetryEvent::CommandFailed(
                        stream_id=self.stream_id,
                        stream_type=self.stream_type,
                        error_kind=@eventing_bridge.classify_store_error(err),
                      ),
                    )
                    return (next_hydrated, Err(err), should_stop)
                  }
                }
              }
              _ => ()
            }
            self.observer.record(
              @eventing_bridge.EventingTelemetryEvent::CommandExecuted(
                stream_id=self.stream_id,
                stream_type=self.stream_type,
                outcome=@eventing_bridge.CommandOutcomeKind::Accepted,
                emitted_count=saturating_event_count(stored_events.length()),
              ),
            )
            return (
              next_hydrated,
              Ok(
                @eventing.CommandOutcome::Accepted(
                  state=new_state,
                  events=stored_events,
                ),
              ),
              should_stop,
            )
          }
        }
      }
    }
  }
  let unexpected = @eventing.EventStoreError::StorageError(
    reason="retry loop terminated unexpectedly",
  )
  self.observer.record(
    @eventing_bridge.EventingTelemetryEvent::CommandFailed(
      stream_id=self.stream_id,
      stream_type=self.stream_type,
      error_kind=@eventing_bridge.classify_store_error(unexpected),
    ),
  )
  (hydrated, Err(unexpected), false)
}

///|
fn[C, S, E, R] decider_loop_from(
  config : DeciderConfig[C, S, E, R],
  initial_hydrated : HydratedState[S],
) -> @actors_rt.Receive[DeciderMessage[C, S, E, R], S] {
  @actors_rt.done(()).bind(_ => {
    let latest = Ref(initial_hydrated)
    @actors_rt.receive_loop(initial_hydrated, (current, message) => {
      match message {
        Execute(command~, metadata~, reply~) => {
          let (next, result, should_stop) = config.execute(
            current, command, metadata,
          )
          latest.val = next
          ignore(reply.send(result))
          if should_stop {
            @actors_rt.Next::Stop
          } else {
            @actors_rt.Next::Continue(next)
          }
        }
        QueryState(reply~) => {
          ignore(reply.send(current.state))
          @actors_rt.Next::Continue(current)
        }
        Stop => @actors_rt.Next::Stop
      }
    }).map(_ => latest.val.state)
  })
}

///|
/// Build an immutable `@actors_rt.Receive` value for a single-writer
/// `DeciderActor` bound to `stream_id`.
///
/// The receive hydrates state and `StreamVersion` once at startup (using
/// optional `snapshots` and `upcaster`), processes `Execute`, `QueryState`, and
/// `Stop` messages sequentially against the warm state, re-hydrates on
/// `ConcurrencyConflict` up to `retry_policy`, persists snapshots per
/// `SnapshotPolicy`, and returns the final hydrated state `S` on stop or
/// mailbox close. Tests can run this value directly with
/// `@actors_rt.run_messages` or `@actors_rt.run_test`.
pub fn[C, S, E, R, ES : @eventing.EventStore] decider_receive(
  stream_id~ : @eventing.StreamId,
  store~ : ES,
  decider~ : @eventing.Decider[C, S, E, R],
  codec~ : @eventing.EventCodec[E],
  id_generator~ : @eventing.IdGenerator,
  upcaster? : @eventing.Upcaster,
  stream_type? : @eventing.StreamType,
  read_batch_size? : @eventing.BatchSize,
  retry_policy~ : @eventing.RetryPolicy = @eventing.RetryPolicy::default(),
  snapshots? : SnapshotConfig[S],
  terminal_behavior~ : TerminalBehavior = TerminalBehavior::KeepAlive,
  fan_out? : EventFanOut[E],
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
) -> @actors_rt.Receive[DeciderMessage[C, S, E, R], S] {
  let config = DeciderConfig::new(
    stream_id, store, decider, codec, id_generator, upcaster, stream_type, read_batch_size,
    retry_policy, snapshots, terminal_behavior, fan_out, observer,
  )
  @actors_rt.done(()).bind(_ => {
    let hydrated = config.hydrate()
    decider_loop_from(config, hydrated)
  })
}

///|
/// Send-only handle for communicating with a single-writer `DeciderActor`.
pub struct DeciderActorRef[C, S, E, R] {
  priv stream_id : @eventing.StreamId
  priv actor_ref : @actors_rt.ActorRef[DeciderMessage[C, S, E, R]]
}

///|
/// Return the `StreamId` owned by this decider actor.
pub fn[C, S, E, R] DeciderActorRef::stream_id(
  self : DeciderActorRef[C, S, E, R],
) -> @eventing.StreamId {
  self.stream_id
}

///|
/// Return the underlying actor address.
pub fn[C, S, E, R] DeciderActorRef::address(
  self : DeciderActorRef[C, S, E, R],
) -> @actors_rt.ActorAddress {
  self.actor_ref.address()
}

///|
/// Return the raw `@actors_rt.ActorRef` for the decider message protocol.
pub fn[C, S, E, R] DeciderActorRef::actor_ref(
  self : DeciderActorRef[C, S, E, R],
) -> @actors_rt.ActorRef[DeciderMessage[C, S, E, R]] {
  self.actor_ref
}

///|
/// Return a `@actors_rt.Subject` targeting this decider actor.
pub fn[C, S, E, R] DeciderActorRef::to_subject(
  self : DeciderActorRef[C, S, E, R],
) -> @actors_rt.Subject[DeciderMessage[C, S, E, R]] {
  self.actor_ref.to_subject()
}

///|
/// Execute `command` against the stream with optional `metadata` and wait for
/// the reply under `timeout`.
///
/// Raises `@eventing.EventStoreError` when persistence or hydration fails, or
/// `@actors_rt.ActorError` when the actor is closed or the wait times out.
pub async fn[C, S, E, R] DeciderActorRef::execute(
  self : DeciderActorRef[C, S, E, R],
  command : C,
  metadata~ : @eventing.EventMetadata = @eventing.EventMetadata::empty(),
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> @eventing.CommandOutcome[S, E, R] {
  match
    self.actor_ref.ask(
      reply => DeciderMessage::Execute(command~, metadata~, reply~),
      timeout~,
    ) {
    Ok(outcome) => outcome
    Err(err) => raise err
  }
}

///|
/// Query the warm in-memory state of the decider actor under `timeout`.
pub async fn[C, S, E, R] DeciderActorRef::state(
  self : DeciderActorRef[C, S, E, R],
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> S {
  self.actor_ref.ask(reply => DeciderMessage::QueryState(reply~), timeout~)
}

///|
/// Request graceful termination of the decider actor.
pub async fn[C, S, E, R] DeciderActorRef::stop(
  self : DeciderActorRef[C, S, E, R],
) -> Unit raise @actors_rt.ActorError {
  self.actor_ref.send(DeciderMessage::Stop)
}

///|
/// Request graceful termination without blocking on a full mailbox.
pub fn[C, S, E, R] DeciderActorRef::try_stop(
  self : DeciderActorRef[C, S, E, R],
) -> @actors_policy.Admission {
  self.actor_ref.try_send(DeciderMessage::Stop)
}

///|
/// Owner handle of a warm single-writer event-sourced `DeciderActor`.
pub struct DeciderActor[C, S, E, R] {
  priv stream_id : @eventing.StreamId
  priv actor : @actors_rt.Actor[DeciderMessage[C, S, E, R], S]
}

///|
/// Hydrate `stream_id` once from `store` (with optional `snapshots` and
/// `upcaster`) and spawn a single-writer `DeciderActor` inside `scope`.
///
/// Raises `@eventing.EventStoreError` if startup hydration fails, or
/// `@actors_rt.ActorError` if `scope` cannot admit the actor.
pub async fn[C, S, E, R, ES : @eventing.EventStore] DeciderActor::spawn(
  scope : @actors_rt.Scope,
  stream_id~ : @eventing.StreamId,
  store~ : ES,
  decider~ : @eventing.Decider[C, S, E, R],
  codec~ : @eventing.EventCodec[E],
  id_generator~ : @eventing.IdGenerator,
  upcaster? : @eventing.Upcaster,
  stream_type? : @eventing.StreamType,
  read_batch_size? : @eventing.BatchSize,
  retry_policy~ : @eventing.RetryPolicy = @eventing.RetryPolicy::default(),
  snapshots? : SnapshotConfig[S],
  terminal_behavior~ : TerminalBehavior = TerminalBehavior::KeepAlive,
  fan_out? : EventFanOut[E],
  observer~ : @eventing_bridge.EventingObserver = @eventing_bridge.EventingObserver::noop(),
  mailbox~ : @actors_policy.MailboxPolicy = @actors_policy.MailboxPolicy::default(),
  name? : @actors_policy.ActorName,
  on_stop? : async () -> Unit,
  cleanup_limit? : @lander_core.TimeLimit,
) -> DeciderActor[C, S, E, R] {
  let config = DeciderConfig::new(
    stream_id, store, decider, codec, id_generator, upcaster, stream_type, read_batch_size,
    retry_policy, snapshots, terminal_behavior, fan_out, observer,
  )
  let hydrated = config.hydrate()
  let actor = scope.spawn(mailbox~, name?, on_stop?, cleanup_limit?, _ => {
    decider_loop_from(config, hydrated)
  })
  { stream_id, actor, }
}

///|
/// Return the `StreamId` owned by this decider actor.
pub fn[C, S, E, R] DeciderActor::stream_id(
  self : DeciderActor[C, S, E, R],
) -> @eventing.StreamId {
  self.stream_id
}

///|
/// Return the underlying actor address.
pub fn[C, S, E, R] DeciderActor::address(
  self : DeciderActor[C, S, E, R],
) -> @actors_rt.ActorAddress {
  self.actor.address()
}

///|
/// Return a send-only `DeciderActorRef` targeting this actor.
pub fn[C, S, E, R] DeciderActor::to_ref(
  self : DeciderActor[C, S, E, R],
) -> DeciderActorRef[C, S, E, R] {
  { stream_id: self.stream_id, actor_ref: self.actor.to_ref(), }
}

///|
/// Return the current lifecycle snapshot of the underlying actor.
pub fn[C, S, E, R] DeciderActor::status(
  self : DeciderActor[C, S, E, R],
) -> @actors_rt.ActorStatus {
  self.actor.status()
}

///|
/// Execute `command` against the stream with optional `metadata`.
pub async fn[C, S, E, R] DeciderActor::execute(
  self : DeciderActor[C, S, E, R],
  command : C,
  metadata~ : @eventing.EventMetadata = @eventing.EventMetadata::empty(),
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> @eventing.CommandOutcome[S, E, R] {
  self.to_ref().execute(command, metadata~, timeout~)
}

///|
/// Query the warm in-memory state of the decider actor.
pub async fn[C, S, E, R] DeciderActor::state(
  self : DeciderActor[C, S, E, R],
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> S {
  self.to_ref().state(timeout~)
}

///|
/// Request graceful termination of the decider actor.
pub async fn[C, S, E, R] DeciderActor::stop(
  self : DeciderActor[C, S, E, R],
) -> Unit raise @actors_rt.ActorError {
  self.to_ref().stop()
}

///|
/// Wait until the decider actor stops and return its final hydrated state.
pub async fn[C, S, E, R] DeciderActor::join(
  self : DeciderActor[C, S, E, R],
) -> S {
  self.actor.join()
}

///|
/// Cancel the decider actor and discard queued messages.
pub fn[C, S, E, R] DeciderActor::cancel(
  self : DeciderActor[C, S, E, R],
) -> Unit {
  self.actor.cancel()
}

///|
/// Seal the mailbox, process remaining queued messages, and wait for exit.
pub async fn[C, S, E, R] DeciderActor::drain(
  self : DeciderActor[C, S, E, R],
) -> Unit {
  self.actor.drain()
}
