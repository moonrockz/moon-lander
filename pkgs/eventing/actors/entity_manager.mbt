///|
/// Private message protocol for an entity actor owned by an `EntityManager`.
/// Returns `(result, should_stop)` on `RunCommand` so the dispatcher observes
/// `TerminalBehavior::StopAfterReply` without racing against a stale handle.
priv enum EntityActorMessage[C, S, E, R] {
  RunCommand(
    command~ : C,
    metadata~ : @eventing.EventMetadata,
    reply~ : @actors_rt.Reply[
      (
        Result[@eventing.CommandOutcome[S, E, R], @eventing.EventStoreError],
        Bool,
      ),
    ],
  )
  ReadState(reply~ : @actors_rt.Reply[S])
}

///|
priv enum WaiterOp[C, S, E, R] {
  ExecCommand(
    command~ : C,
    metadata~ : @eventing.EventMetadata,
    reply~ : @actors_rt.Reply[
      Result[@eventing.CommandOutcome[S, E, R], EntityManagerError],
    ],
  )
  ReadEntityState(reply~ : @actors_rt.Reply[Result[S, EntityManagerError]])
}

///|
priv struct PendingWaiter[C, S, E, R] {
  stream_id : @eventing.StreamId
  cancelled : Ref[Bool]
  op : WaiterOp[C, S, E, R]
}

///|
fn[C, S, E, R] PendingWaiter::fail(
  self : PendingWaiter[C, S, E, R],
  error : EntityManagerError,
) -> Unit {
  match self.op {
    ExecCommand(reply~, ..) => ignore(reply.send(Err(error)))
    ReadEntityState(reply~) => ignore(reply.send(Err(error)))
  }
}

///|
priv struct LiveEntity[C, S, E, R] {
  actor : @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit]
  dispatcher : @actors_rt.Actor[(WaiterId, PendingWaiter[C, S, E, R]), Unit]
}

///|
priv enum RegistryMessage[C, S, E, R] {
  Submit(waiter_id~ : WaiterId, waiter~ : PendingWaiter[C, S, E, R])
  CancelWaiter(stream_id~ : @eventing.StreamId, waiter_id~ : WaiterId)
  ActivationSucceeded(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    actor~ : @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
  )
  ActivationFailed(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    error~ : EntityManagerError,
  )
  OperationCompleted(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    waiter_id~ : WaiterId,
  )
  DispatchClosed(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    waiter_id~ : WaiterId,
    waiter~ : PendingWaiter[C, S, E, R],
  )
  ActorTerminated(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    waiter_id~ : WaiterId?,
    error~ : EntityManagerError?,
  )
  IdleTimerFired(stream_id~ : @eventing.StreamId, generation~ : Generation)
  RetirementCompleted(
    stream_id~ : @eventing.StreamId,
    generation~ : Generation,
    error~ : EntityManagerError?,
  )
  BeginStop(reply~ : @actors_rt.Reply[Unit])
}

///|
fn as_actor_error(err : Error) -> @actors_rt.ActorError? {
  match err {
    @actors_rt.ScopeClosed as e => Some(e)
    @actors_rt.NameInUse(_) as e => Some(e)
    @actors_rt.Closed(_) as e => Some(e)
    @actors_rt.TimedOut(_) as e => Some(e)
    @actors_rt.ActorFailed(_, _) as e => Some(e)
    @actors_rt.ActorCancelled(_) as e => Some(e)
    @actors_rt.TopicClosed as e => Some(e)
    @actors_rt.DestinationClosed as e => Some(e)
    @actors_rt.CleanupFailed(..) as e => Some(e)
    @actors_rt.CleanupTimedOut(..) as e => Some(e)
    _ => None
  }
}

///|
fn as_store_error(err : Error) -> @eventing.EventStoreError? {
  match err {
    @eventing.ConcurrencyConflict(..) as e => Some(e)
    @eventing.DuplicateEventId(..) as e => Some(e)
    @eventing.CodecError(_) as e => Some(e)
    @eventing.InvalidStream(..) as e => Some(e)
    @eventing.StorageError(..) as e => Some(e)
    _ => None
  }
}

///|
/// Scoped manager for a typed family of event-sourced entities sharing one
/// decider protocol.
///
/// Each entity key `K` resolves to a `@eventing.StreamId` before activation.
/// Equivalent keys share one activation and at most one live writer inside the
/// manager. Underlying actor handles remain private so callers cannot bypass
/// retirement fencing or shutdown guarantees.
pub struct EntityManager[K, C, S, E, R] {
  priv resolve_key : (K) -> @eventing.StreamId
  priv registry : @actors_rt.Actor[RegistryMessage[C, S, E, R], Unit]
  priv next_waiter : Ref[Int64]
  priv clean_stopped : Ref[Bool]
}

///|
fn[C, S, E, R] entity_actor_step(
  config : DeciderConfig[C, S, E, R],
) -> async (HydratedState[S], EntityActorMessage[C, S, E, R]) -> @actors_rt.Next[
  HydratedState[S],
] {
  async fn(current, message) {
    match message {
      RunCommand(command~, metadata~, reply~) => {
        let (next, result, should_stop) = config.execute(
          current, command, metadata,
        )
        ignore(reply.send((result, should_stop)))
        if should_stop {
          @actors_rt.Next::Stop
        } else {
          @actors_rt.Next::Continue(next)
        }
      }
      ReadState(reply~) => {
        ignore(reply.send(current.state))
        @actors_rt.Next::Continue(current)
      }
    }
  }
}

///|
async fn[C, S, E, R] join_entity_after_exit(
  actor : @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
  stream_id : @eventing.StreamId,
) -> EntityManagerError? {
  try {
    actor.join()
    None
  } catch {
    @actors_rt.Closed(_) => None
    other =>
      match as_actor_error(other) {
        Some(actor_err) =>
          Some(EntityManagerError::ActorFailed(stream_id~, error=actor_err))
        None => raise other
      }
  }
}

///|
fn[C, S, E, R] spawn_dispatcher(
  child_scope : @actors_rt.Scope,
  registry_ref : @actors_rt.ActorRef[RegistryMessage[C, S, E, R]],
  stream_id : @eventing.StreamId,
  generation : Generation,
  actor : @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
) -> @actors_rt.Actor[(WaiterId, PendingWaiter[C, S, E, R]), Unit] raise @actors_rt.ActorError {
  child_scope.start(
    (),
    (_, item) => {
      let (waiter_id, waiter) = item
      // Skip cancelled or timed-out waiters before admitting them to the
      // entity actor's mailbox.
      if waiter.cancelled.val {
        ignore(
          registry_ref.try_send(
            RegistryMessage::OperationCompleted(
              stream_id~,
              generation~,
              waiter_id~,
            ),
          ),
        )
        return @actors_rt.Next::Continue(())
      }
      match waiter.op {
        ExecCommand(command~, metadata~, reply~) => {
          let outcome : Result[
            (
              Result[
                @eventing.CommandOutcome[S, E, R],
                @eventing.EventStoreError,
              ],
              Bool,
            ),
            @actors_rt.ActorError,
          ] = Ok(
            actor.ask(
              inner_reply => {
                EntityActorMessage::RunCommand(
                  command~,
                  metadata~,
                  reply=inner_reply,
                )
              },
              timeout=@actors_rt.WaitPolicy::UntilStopped,
            ),
          ) catch {
            other =>
              match as_actor_error(other) {
                Some(actor_err) => Err(actor_err)
                None => raise other
              }
          }
          match outcome {
            Ok((result, should_stop)) => {
              let mapped = match result {
                Ok(cmd_outcome) => Ok(cmd_outcome)
                Err(store_err) =>
                  Err(
                    EntityManagerError::StoreError(stream_id~, error=store_err),
                  )
              }
              ignore(reply.send(mapped))
              if should_stop {
                let join_err = join_entity_after_exit(actor, stream_id)
                ignore(
                  registry_ref.try_send(
                    RegistryMessage::ActorTerminated(
                      stream_id~,
                      generation~,
                      waiter_id=Some(waiter_id),
                      error=join_err,
                    ),
                  ),
                )
                @actors_rt.Next::Stop
              } else {
                ignore(
                  registry_ref.try_send(
                    RegistryMessage::OperationCompleted(
                      stream_id~,
                      generation~,
                      waiter_id~,
                    ),
                  ),
                )
                @actors_rt.Next::Continue(())
              }
            }
            Err(@actors_rt.Closed(_)) => {
              let join_err = join_entity_after_exit(actor, stream_id)
              match join_err {
                Some(err) => {
                  ignore(reply.send(Err(err)))
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::ActorTerminated(
                        stream_id~,
                        generation~,
                        waiter_id=Some(waiter_id),
                        error=Some(err),
                      ),
                    ),
                  )
                }
                None =>
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::DispatchClosed(
                        stream_id~,
                        generation~,
                        waiter_id~,
                        waiter~,
                      ),
                    ),
                  )
              }
              @actors_rt.Next::Stop
            }
            Err(@actors_rt.ActorFailed(_, err)) => {
              let mgr_err = EntityManagerError::ActorFailed(
                stream_id~,
                error=err,
              )
              ignore(reply.send(Err(mgr_err)))
              ignore(
                registry_ref.try_send(
                  RegistryMessage::ActorTerminated(
                    stream_id~,
                    generation~,
                    waiter_id=Some(waiter_id),
                    error=Some(mgr_err),
                  ),
                ),
              )
              @actors_rt.Next::Stop
            }
            Err(err) => {
              let mgr_err = EntityManagerError::ActorFailed(
                stream_id~,
                error=err,
              )
              ignore(reply.send(Err(mgr_err)))
              ignore(
                registry_ref.try_send(
                  RegistryMessage::ActorTerminated(
                    stream_id~,
                    generation~,
                    waiter_id=Some(waiter_id),
                    error=Some(mgr_err),
                  ),
                ),
              )
              @actors_rt.Next::Stop
            }
          }
        }
        ReadEntityState(reply~) => {
          let outcome : Result[S, @actors_rt.ActorError] = Ok(
            actor.ask(
              inner_reply => EntityActorMessage::ReadState(reply=inner_reply),
              timeout=@actors_rt.WaitPolicy::UntilStopped,
            ),
          ) catch {
            other =>
              match as_actor_error(other) {
                Some(actor_err) => Err(actor_err)
                None => raise other
              }
          }
          match outcome {
            Ok(state) => {
              ignore(reply.send(Ok(state)))
              ignore(
                registry_ref.try_send(
                  RegistryMessage::OperationCompleted(
                    stream_id~,
                    generation~,
                    waiter_id~,
                  ),
                ),
              )
              @actors_rt.Next::Continue(())
            }
            Err(@actors_rt.Closed(_)) => {
              let join_err = join_entity_after_exit(actor, stream_id)
              match join_err {
                Some(err) => {
                  ignore(reply.send(Err(err)))
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::ActorTerminated(
                        stream_id~,
                        generation~,
                        waiter_id=Some(waiter_id),
                        error=Some(err),
                      ),
                    ),
                  )
                }
                None =>
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::DispatchClosed(
                        stream_id~,
                        generation~,
                        waiter_id~,
                        waiter~,
                      ),
                    ),
                  )
              }
              @actors_rt.Next::Stop
            }
            Err(@actors_rt.ActorFailed(_, err)) => {
              let mgr_err = EntityManagerError::ActorFailed(
                stream_id~,
                error=err,
              )
              ignore(reply.send(Err(mgr_err)))
              ignore(
                registry_ref.try_send(
                  RegistryMessage::ActorTerminated(
                    stream_id~,
                    generation~,
                    waiter_id=Some(waiter_id),
                    error=Some(mgr_err),
                  ),
                ),
              )
              @actors_rt.Next::Stop
            }
            Err(err) => {
              let mgr_err = EntityManagerError::ActorFailed(
                stream_id~,
                error=err,
              )
              ignore(reply.send(Err(mgr_err)))
              ignore(
                registry_ref.try_send(
                  RegistryMessage::ActorTerminated(
                    stream_id~,
                    generation~,
                    waiter_id=Some(waiter_id),
                    error=Some(mgr_err),
                  ),
                ),
              )
              @actors_rt.Next::Stop
            }
          }
        }
      }
    },
    mailbox=@actors_policy.MailboxPolicy::Unbounded,
  )
}

///|
fn[C, S, E, R] spawn_activation_worker(
  child_scope : @actors_rt.Scope,
  registry_ref : @actors_rt.ActorRef[RegistryMessage[C, S, E, R]],
  stream_id : @eventing.StreamId,
  generation : Generation,
  make_config : (@eventing.StreamId) -> DeciderConfig[C, S, E, R],
  options : EntityManagerOptions,
  on_stop : ((@eventing.StreamId) -> async () -> Unit)?,
) -> Unit {
  let _ : @actors_rt.Actor[Unit, Unit]? = Some(
    child_scope.spawn(
      _ => {
        @actors_rt.done(()).bind(_ => {
          let config = make_config(stream_id)
          let started : Result[
            @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
            EntityManagerError,
          ] = try {
            let actor = child_scope.start_with(
              setup => {
                if on_stop is Some(hook) {
                  setup.on_stop(hook(stream_id))
                }
                config.hydrate()
              },
              entity_actor_step(config),
              mailbox=options.mailbox(),
              cleanup_limit=options.cleanup_limit(),
            )
            Ok(actor)
          } catch {
            other =>
              match as_store_error(other) {
                Some(store_err) =>
                  Err(
                    EntityManagerError::StoreError(stream_id~, error=store_err),
                  )
                None =>
                  match as_actor_error(other) {
                    Some(actor_err) =>
                      Err(
                        EntityManagerError::ActorFailed(
                          stream_id~,
                          error=actor_err,
                        ),
                      )
                    None => raise other
                  }
              }
          }
          match started {
            Ok(actor) => {
              let admission = registry_ref.try_send(
                RegistryMessage::ActivationSucceeded(
                  stream_id~,
                  generation~,
                  actor~,
                ),
              )
              if admission != @actors_policy.Admission::Accepted {
                actor.cancel()
                ignore(join_entity_after_exit(actor, stream_id))
              }
            }
            Err(mgr_err) =>
              ignore(
                registry_ref.try_send(
                  RegistryMessage::ActivationFailed(
                    stream_id~,
                    generation~,
                    error=mgr_err,
                  ),
                ),
              )
          }
          @actors_rt.done(())
        })
      },
      mailbox=@actors_policy.MailboxPolicy::Unbounded,
    ),
  ) catch {
    err => {
      ignore(
        registry_ref.try_send(
          RegistryMessage::ActivationFailed(
            stream_id~,
            generation~,
            error=EntityManagerError::ActorFailed(stream_id~, error=err),
          ),
        ),
      )
      None
    }
  }
}

///|
fn[C, S, E, R] spawn_retirement_worker(
  child_scope : @actors_rt.Scope,
  registry_ref : @actors_rt.ActorRef[RegistryMessage[C, S, E, R]],
  stream_id : @eventing.StreamId,
  generation : Generation,
  actor : @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
  dispatcher : @actors_rt.Actor[(WaiterId, PendingWaiter[C, S, E, R]), Unit]?,
) -> Unit {
  let _ : @actors_rt.Actor[Unit, Unit]? = Some(
    child_scope.spawn(
      _ => {
        @actors_rt.done(()).bind(_ => {
          if dispatcher is Some(disp) {
            ignore(disp.close())
            ignore(
              disp.join() catch {
                other =>
                  match as_actor_error(other) {
                    Some(_) => ()
                    None => raise other
                  }
              },
            )
          }
          let retire_err : EntityManagerError? = try {
            actor.drain()
            None
          } catch {
            @actors_rt.Closed(_) => None
            other =>
              match as_actor_error(other) {
                Some(actor_err) =>
                  Some(
                    EntityManagerError::ActorFailed(stream_id~, error=actor_err),
                  )
                None => raise other
              }
          }
          ignore(
            registry_ref.try_send(
              RegistryMessage::RetirementCompleted(
                stream_id~,
                generation~,
                error=retire_err,
              ),
            ),
          )
          @actors_rt.done(())
        })
      },
      mailbox=@actors_policy.MailboxPolicy::Unbounded,
    ),
  ) catch {
    err => {
      actor.cancel()
      ignore(
        registry_ref.try_send(
          RegistryMessage::RetirementCompleted(
            stream_id~,
            generation~,
            error=Some(EntityManagerError::ActorFailed(stream_id~, error=err)),
          ),
        ),
      )
      None
    }
  }
}

///|
/// Spawn a scoped `EntityManager` inside `scope`.
///
/// The manager resolves each caller key `K` with `resolve_key` into a stable
/// `@eventing.StreamId`, shares one activation per stream, runs recovery and
/// cleanup outside the registry actor, enforces `options` capacity and idle
/// policies, and joins all owned entities on `stop()` or owner scope exit.
pub fn[K, C, S, E, R, ES : @eventing.EventStore] EntityManager::spawn(
  scope : @actors_rt.Scope,
  resolve_key~ : (K) -> @eventing.StreamId,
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
  options~ : EntityManagerOptions = EntityManagerOptions::default(),
  on_stop? : (@eventing.StreamId) -> async () -> Unit,
  name? : @actors_policy.ActorName,
) -> EntityManager[K, C, S, E, R] raise @actors_rt.ActorError {
  let make_config = (stream_id : @eventing.StreamId) => {
    DeciderConfig::new(
      stream_id, store, decider, codec, id_generator, upcaster, stream_type, read_batch_size,
      retry_policy, snapshots, terminal_behavior, fan_out, observer,
    )
  }
  let clean_stopped : Ref[Bool] = Ref(false)
  let registry = scope.spawn(
    mailbox=@actors_policy.MailboxPolicy::Unbounded,
    name?,
    ctx => {
      let child_scope = ctx.scope()
      let registry_ref = ctx.self_ref()
      let idle_timers : @actors_rt.Timers[
        RegistryMessage[C, S, E, R],
        @eventing.StreamId,
      ] = ctx.timers()
      let state = EntityRegistry::new(options)
      let waiters : Map[WaiterId, PendingWaiter[C, S, E, R]] = Map([])
      let live : Map[StreamGeneration, LiveEntity[C, S, E, R]] = Map([])
      let obsolete_actors : Map[
        StreamGeneration,
        @actors_rt.Actor[EntityActorMessage[C, S, E, R], Unit],
      ] = Map([])
      let stop_waiters : Array[@actors_rt.Reply[Unit]] = []

      fn run_actions(actions : Array[RegistryAction]) -> Bool {
        let mut should_stop_registry = false
        for action in actions {
          match action {
            StartActivation(stream_id~, generation~) =>
              spawn_activation_worker(
                child_scope, registry_ref, stream_id, generation, make_config, options,
                on_stop,
              )
            Dispatch(stream_id~, generation~, waiter_id~) =>
              match
                (live.get({ stream_id, generation, }), waiters.get(waiter_id)) {
                (Some(entity), Some(waiter)) => {
                  waiters.remove(waiter_id)
                  let admission = entity.dispatcher.try_send(
                    (waiter_id, waiter),
                  )
                  if admission != @actors_policy.Admission::Accepted {
                    waiter.fail(EntityManagerError::Stopped(stream_id~))
                  }
                }
                (None, Some(waiter)) => {
                  waiters.remove(waiter_id)
                  waiter.fail(EntityManagerError::Stopped(stream_id~))
                }
                _ => ()
              }
            ArmIdleTimer(stream_id~, generation~, delay~) =>
              idle_timers.start_single(
                stream_id,
                delay,
                RegistryMessage::IdleTimerFired(stream_id~, generation~),
              ) catch {
                _ => ()
              }
            CancelIdleTimer(stream_id~) => idle_timers.cancel(stream_id)
            RetireActor(stream_id~, generation~) => {
              let key : StreamGeneration = { stream_id, generation, }
              match live.get(key) {
                Some(entity) => {
                  live.remove(key)
                  spawn_retirement_worker(
                    child_scope,
                    registry_ref,
                    stream_id,
                    generation,
                    entity.actor,
                    Some(entity.dispatcher),
                  )
                }
                None =>
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::RetirementCompleted(
                        stream_id~,
                        generation~,
                        error=None,
                      ),
                    ),
                  )
              }
            }
            CleanupObsoleteActor(stream_id~, generation~) => {
              let key : StreamGeneration = { stream_id, generation, }
              match obsolete_actors.get(key) {
                Some(actor) => {
                  obsolete_actors.remove(key)
                  spawn_retirement_worker(
                    child_scope,
                    registry_ref,
                    stream_id,
                    generation,
                    actor,
                    None,
                  )
                }
                None =>
                  ignore(
                    registry_ref.try_send(
                      RegistryMessage::RetirementCompleted(
                        stream_id~,
                        generation~,
                        error=None,
                      ),
                    ),
                  )
              }
            }
            RejectWaiter(waiter_id~, error~) =>
              if waiters.get(waiter_id) is Some(waiter) {
                waiters.remove(waiter_id)
                waiter.fail(error)
              }
            NotifyShutdownComplete => {
              clean_stopped.val = true
              let pending_stops = stop_waiters.copy()
              stop_waiters.clear()
              for reply in pending_stops {
                ignore(reply.send(()))
              }
              should_stop_registry = true
            }
          }
        }
        should_stop_registry
      }

      @actors_rt.receive_loop((), (_, message) => {
        let actions = match message {
          Submit(waiter_id~, waiter~) => {
            waiters[waiter_id] = waiter
            state.enqueue(waiter.stream_id, waiter_id)
          }
          CancelWaiter(stream_id~, waiter_id~) => {
            waiters.remove(waiter_id)
            state.cancel_waiter(stream_id, waiter_id)
          }
          ActivationSucceeded(stream_id~, generation~, actor~) => {
            let key : StreamGeneration = { stream_id, generation, }
            let next_actions = state.activation_succeeded(stream_id, generation)
            let is_obsolete = next_actions
              .iter()
              .any(a => a is RegistryAction::CleanupObsoleteActor(..))
            if is_obsolete {
              obsolete_actors[key] = actor
            } else {
              let dispatcher_res : Result[
                @actors_rt.Actor[(WaiterId, PendingWaiter[C, S, E, R]), Unit],
                @actors_rt.ActorError,
              ] = Ok(
                spawn_dispatcher(
                  child_scope, registry_ref, stream_id, generation, actor,
                ),
              ) catch {
                err => Err(err)
              }
              match dispatcher_res {
                Ok(dispatcher) => live[key] = { actor, dispatcher, }
                Err(err) => {
                  actor.cancel()
                  let term_actions = state.actor_terminated(
                    stream_id,
                    generation,
                    None,
                    Some(EntityManagerError::ActorFailed(stream_id~, error=err)),
                  )
                  return if run_actions(term_actions) {
                    @actors_rt.Next::Stop
                  } else {
                    @actors_rt.Next::Continue(())
                  }
                }
              }
            }
            next_actions
          }
          ActivationFailed(stream_id~, generation~, error~) =>
            state.activation_failed(stream_id, generation, error)
          OperationCompleted(stream_id~, generation~, waiter_id~) =>
            state.operation_completed(stream_id, generation, waiter_id)
          DispatchClosed(stream_id~, generation~, waiter_id~, waiter~) => {
            live.remove({ stream_id, generation, })
            waiters[waiter_id] = waiter
            state.dispatch_closed(stream_id, generation, waiter_id)
          }
          ActorTerminated(stream_id~, generation~, waiter_id~, error~) => {
            live.remove({ stream_id, generation, })
            state.actor_terminated(stream_id, generation, waiter_id, error)
          }
          IdleTimerFired(stream_id~, generation~) =>
            state.idle_timer_fired(stream_id, generation)
          RetirementCompleted(stream_id~, generation~, error~) =>
            state.retirement_completed(stream_id, generation, error)
          BeginStop(reply~) => {
            stop_waiters.push(reply)
            state.begin_stop()
          }
        }
        if run_actions(actions) {
          @actors_rt.Next::Stop
        } else {
          @actors_rt.Next::Continue(())
        }
      }).map(_ => ())
    },
  )
  { resolve_key, registry, next_waiter: Ref(1L), clean_stopped, }
}

///|
fn[K, C, S, E, R] EntityManager::allocate_waiter_id(
  self : EntityManager[K, C, S, E, R],
) -> WaiterId {
  let id = self.next_waiter.val
  self.next_waiter.val = id + 1L
  { id, }
}

///|
/// Execute `command` against the entity resolved from `key`, forwarding
/// `metadata` and enforcing one end-to-end `timeout` from lookup through
/// activation, admission, and reply.
pub async fn[K, C, S, E, R] EntityManager::execute(
  self : EntityManager[K, C, S, E, R],
  key : K,
  command : C,
  metadata~ : @eventing.EventMetadata = @eventing.EventMetadata::empty(),
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> @eventing.CommandOutcome[S, E, R] {
  let stream_id = (self.resolve_key)(key)
  let waiter_id = self.allocate_waiter_id()
  let cancelled : Ref[Bool] = Ref(false)
  let completed : Ref[Bool] = Ref(false)
  defer (if !completed.val {
    cancelled.val = true
    ignore(
      self.registry.try_send(
        RegistryMessage::CancelWaiter(stream_id~, waiter_id~),
      ),
    )
  })
  let answer = self.registry.try_ask(
    reply => {
      RegistryMessage::Submit(waiter_id~, waiter={
        stream_id,
        cancelled,
        op: WaiterOp::ExecCommand(command~, metadata~, reply~),
      })
    },
    timeout~,
  ) catch {
    @actors_rt.Closed(_) | @actors_rt.ScopeClosed =>
      raise EntityManagerError::Stopped(stream_id~)
    @actors_rt.ActorFailed(_, err) =>
      raise EntityManagerError::ActorFailed(stream_id~, error=err)
    other =>
      match as_actor_error(other) {
        Some(actor_err) =>
          raise EntityManagerError::ActorFailed(stream_id~, error=actor_err)
        None => raise other
      }
  }
  match answer {
    Some(Ok(outcome)) => {
      completed.val = true
      outcome
    }
    Some(Err(err)) => {
      completed.val = true
      raise err
    }
    None =>
      match timeout {
        @actors_rt.WaitPolicy::Within(limit) =>
          raise EntityManagerError::TimedOut(stream_id~, limit~)
        @actors_rt.WaitPolicy::UntilStopped =>
          abort("indefinite ask returned None")
      }
  }
}

///|
/// Query the warm in-memory state of the entity resolved from `key`, activating
/// it first if needed and enforcing one end-to-end `timeout`.
pub async fn[K, C, S, E, R] EntityManager::state(
  self : EntityManager[K, C, S, E, R],
  key : K,
  timeout~ : @actors_rt.WaitPolicy = @actors_rt.WaitPolicy::default(),
) -> S {
  let stream_id = (self.resolve_key)(key)
  let waiter_id = self.allocate_waiter_id()
  let cancelled : Ref[Bool] = Ref(false)
  let completed : Ref[Bool] = Ref(false)
  defer (if !completed.val {
    cancelled.val = true
    ignore(
      self.registry.try_send(
        RegistryMessage::CancelWaiter(stream_id~, waiter_id~),
      ),
    )
  })
  let answer = self.registry.try_ask(
    reply => {
      RegistryMessage::Submit(waiter_id~, waiter={
        stream_id,
        cancelled,
        op: WaiterOp::ReadEntityState(reply~),
      })
    },
    timeout~,
  ) catch {
    @actors_rt.Closed(_) | @actors_rt.ScopeClosed =>
      raise EntityManagerError::Stopped(stream_id~)
    @actors_rt.ActorFailed(_, err) =>
      raise EntityManagerError::ActorFailed(stream_id~, error=err)
    other =>
      match as_actor_error(other) {
        Some(actor_err) =>
          raise EntityManagerError::ActorFailed(stream_id~, error=actor_err)
        None => raise other
      }
  }
  match answer {
    Some(Ok(state)) => {
      completed.val = true
      state
    }
    Some(Err(err)) => {
      completed.val = true
      raise err
    }
    None =>
      match timeout {
        @actors_rt.WaitPolicy::Within(limit) =>
          raise EntityManagerError::TimedOut(stream_id~, limit~)
        @actors_rt.WaitPolicy::UntilStopped =>
          abort("indefinite ask returned None")
      }
  }
}

///|
/// Gracefully stop the manager: close ingress, release callers waiting on
/// startup or retirement, drain admitted operations on active entities, clean
/// up any late-starting actors, and join all owned actors before returning.
pub async fn[K, C, S, E, R] EntityManager::stop(
  self : EntityManager[K, C, S, E, R],
) -> Unit {
  self.registry.ask(
    reply => RegistryMessage::BeginStop(reply~),
    timeout=@actors_rt.WaitPolicy::UntilStopped,
  ) catch {
    @actors_rt.Closed(_) if self.clean_stopped.val => ()
    err => raise err
  }
  self.registry.join() catch {
    @actors_rt.Closed(_) if self.clean_stopped.val => ()
    err => raise err
  }
}

///|
/// Cancel the manager and all owned entities immediately.
pub fn[K, C, S, E, R] EntityManager::cancel(
  self : EntityManager[K, C, S, E, R],
) -> Unit {
  self.registry.cancel()
}

///|
/// Wait until the manager and all owned entities have exited.
pub async fn[K, C, S, E, R] EntityManager::join(
  self : EntityManager[K, C, S, E, R],
) -> Unit {
  self.registry.join()
}

///|
/// Return the current lifecycle snapshot of the manager.
pub fn[K, C, S, E, R] EntityManager::status(
  self : EntityManager[K, C, S, E, R],
) -> @actors_rt.ActorStatus {
  self.registry.status()
}
