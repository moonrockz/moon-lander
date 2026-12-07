---
title: Eventing bridges
summary: Connect moonrockz/eventing deciders, projections, and reactors to Moon-Lander mediator, actors, and hosting across all four targets.
order: 1
---
# Eventing bridges

The optional module `moonrockz/moon-lander-eventing` integrates
`moonrockz/eventing` into Moon-Lander applications across `wasm`, `wasm-gc`,
`js`, and `native`. It splits into four isolated packages so each application
imports only the bridges it uses.

```mermaid
flowchart LR
  Cmd["Command"] -->|decider_sender| Med["Mediator bridge"]
  Med -->|append| Store["EventStore"]
  Med -->|post-commit Topic| React["Reactor"]
  React -->|causal metadata| Actor["DeciderActor"]
  Store -->|CatchUpRunner| Host["Hosting projection & reactor services"]
```

## Pick a package

| Package | Role | Imports | Guide |
| --- | --- | --- | --- |
| `moonrockz/moon-lander-eventing` | Error classification, safe clock adapter, backoff and failure policies, secret-safe logging, telemetry observer | `core`, `logging`, `eventing` | [Root package](../../../pkgs/eventing/README.mbt.md) |
| `moonrockz/moon-lander-eventing/mediator` | Async `decider_sender`, post-commit `EventPublisher`, sync `decider_step_sender`, rejection middleware, `reactor_topic_handler` | root, `mediator`, `mediator/async` | [Mediator bridge](../../../pkgs/eventing/mediator/README.mbt.md) |
| `moonrockz/moon-lander-eventing/actors` | Warm single-writer `DeciderActor`, deterministic `decider_receive`, timer-driven `ProjectionActor` | root, `actors`, `actors/runtime` | [Actors bridge](../../../pkgs/eventing/actors/README.mbt.md) |
| `moonrockz/moon-lander-eventing/hosting` | `EventingScope` (`with_eventing`), `runtime_clock`, `projection_service`, `reactor_service` | root, `runtime`, `hosting` | [Hosting bridge](../../../pkgs/eventing/hosting/README.mbt.md) |

## Wire commands through the mediator bridge

Wrap commands in `StreamCommand` and dispatch them through `decider_sender`.
Post-commit `EventPublisher` notifies a mediator `Topic` only after
`EventStore::append` succeeds, and `reactor_topic_handler` propagates
`CorrelationId` and sets `CausationId` from each triggering event ID.

```moonbit notest
let order_runner = @eventing.DeciderRunner(
  store=order_store,
  decider=order_decider(),
  codec=order_codec(),
  id_generator=sequential_ids("ord-evt"),
  stream_type=@eventing.StreamType("order"),
)
let order_sender = @eventing_mediator.decider_sender(
  order_runner,
  publish=@eventing_mediator.EventPublisher::per_event(order_topic),
  observer~,
)
```

In-process topic publication is non-transactional. Pair it with a durable
catch-up projection (`projection_service` or `ProjectionActor`) for
authoritative read models and reactors.

## Keep hot stream state in a DeciderActor

Spawn a warm single-writer `DeciderActor` inside an actor scope when a stream
needs serialized commands without re-reading the event store on every request.
If an external writer updates the stream, the actor re-hydrates on
`ConcurrencyConflict` up to `RetryPolicy`.

```moonbit notest
let fulfillment_actor = @eventing_actors.DeciderActor::spawn(
  actor_scope,
  stream_id=@eventing.StreamId("shipment-order-42"),
  store=fulfillment_store,
  decider=fulfillment_decider(),
  codec=fulfillment_codec(),
  id_generator=sequential_ids("ship-evt"),
  observer~,
)
```

## Run catch-up projections and reactors in a host

Run your host inside `with_eventing` and register catch-up workers with
`projection_service` or `reactor_service`. Both use `moonrockz/moon-lander-runtime`,
wake immediately on `RunningProjection::wake()` or host shutdown, drain any
in-flight batch to save its checkpoint, and apply `TerminalFailureMode` on
terminal errors.

```moonbit notest
let handle = eventing.start_projection(
  @hosting.ServiceName::parse("order-summary"),
  summary_runner,
  options=@eventing_hosting.ProjectionServiceOptions::default().with_poll_interval(
    @lander_core.TimeLimit::seconds(60),
  ),
  logger=memory_logger,
  observer=projection_observer,
)
```

## Four-target testing with zero sleeps

- Unit tests in the root package and sync mediator tests run on `wasm`,
  `wasm-gc`, `js`, and `native`.
- `ProjectionActor` uses `ActorContext::timers()` so polling intervals,
  `wake()`, and exponential backoff run deterministically under `TestClock`.
- On `wasm-gc`, `with_eventing` and `EventingScope::start_projection` run under
  `moonrockz/moon-lander-runtime/driver::run_virtual` with virtual time.
- Run `mise run check:eventing` to verify that every eventing package and
  `tests/eventing-acceptance` runs non-zero tests on all four targets.
