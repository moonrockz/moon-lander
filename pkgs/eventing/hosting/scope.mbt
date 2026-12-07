///|
/// Structured task scope that owns background catch-up projection workers across
/// host start and stop hooks.
///
/// A Moon-Lander host hook must return when startup finishes, so programs run
/// their host inside `with_eventing` (design HST-1). Built on
/// `moonrockz/moon-lander-runtime` so the scope works identically on `wasm`,
/// `wasm-gc`, `js`, and `native`.
pub struct EventingScope {
  priv group : @runtime.TaskGroup
}

///|
/// Run `body` with an `EventingScope` that owns hosted projection workers.
///
/// External cancellation of the calling task does not reach workers before
/// `body` ends, so signal-driven root cancellation (including Moonrun) allows
/// host stop hooks to drain active batches before workers terminate. When
/// `body` returns or raises, every worker that still runs is cancelled and
/// awaited before `with_eventing` exits.
pub async fn[X] with_eventing(body : async (EventingScope) -> X) -> X {
  let result : Ref[X?] = Ref(None)
  let opened : @runtime.Queue[EventingScope] = @runtime.Queue(kind=Unbounded)
  let finished : @runtime.Queue[Unit] = @runtime.Queue(kind=Unbounded)
  @runtime.with_task_group(outer => {
    outer.spawn_bg(() => {
      @runtime.protect_from_cancel(() => {
        @runtime.with_task_group(group => {
          opened.put({ group, })
          finished.get()
          group.return_immediately()
        })
      })
    })
    defer ignore(finished.try_put(()) catch { _ => false })
    result.val = Some(body(opened.get()))
  })
  result.val.unwrap()
}

///|
/// Return an `@eventing.Clock` backed by `@runtime.now()` through the safe
/// root clock adapter.
///
/// On `wasm-gc` this reads the active runtime driver clock (virtual or host);
/// on `wasm`, `js`, and `native` it reads the event-loop wall clock. Negative
/// readings clamp to `@eventing.Timestamp::zero()` without panicking.
pub fn runtime_clock() -> @eventing.Clock {
  @eventing_bridge.clock_from_epoch_millis(() => @runtime.now())
}
