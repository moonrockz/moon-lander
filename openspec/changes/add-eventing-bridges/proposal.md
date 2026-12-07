# Proposal

## Why

An application built on Moon-Lander can use the standalone `moonrockz/eventing`
library for event sourcing, deciders, views, reactors, and catch-up projections,
but Moon-Lander currently provides no framework bridges for it. Each team must
write its own adapters to dispatch `DeciderRunner` commands through a mediator
`Sender`, publish committed `StoredEvent` batches to a `Topic`, isolate
single-writer streams inside `moon-lander-actors`, and run `CatchUpRunner`
workers with graceful shutdown inside `moon-lander-hosting`.

Example: Acme builds an order service with an `Order` decider, an `OrderSummary`
projection, and a `FulfillmentReactor`. Acme wants to send `PlaceOrder` commands
through a mediator pipeline with middleware, keep hot order state inside an
event-sourced actor, run the projection and reactor as hosted services that drain
cleanly on shutdown, and emit structured logs and telemetry through
`moon-lander-logging` across all four targets (`wasm`, `wasm-gc`, `js`, and
`native`).

## What Changes

- Add the optional thirteenth framework module `moonrockz/moon-lander-eventing`
  under `pkgs/eventing/`, importing the published `moonrockz/eventing@0.1.0`
  library at an exact version pin.
- Split the module into four isolated subpackages so callers import only the
  bridges they use:
  - `moonrockz/moon-lander-eventing` (root): shared bridge domain types,
    `EventStoreError` classification and structured log properties, safe
    epoch-millisecond `Clock` adapter, immutable `BackoffPolicy` and
    `FailurePolicy` values, logging enrichment, and `EventingObserver` telemetry
    hooks over `core`, `logging`, and `moonrockz/eventing` only.
  - `moonrockz/moon-lander-eventing/mediator`: async `DeciderRunner` command
    `Sender` bridge, post-commit `StoredEvent` `Topic` publication with explicit
    dispatch and failure policies, pure sync `Decider` `Sender` bridge, domain
    rejection middleware, and `Reactor`-to-`Sender` topic bridge with automatic
    `CorrelationId` and `CausationId` propagation.
  - `moonrockz/moon-lander-eventing/actors`: single-writer event-sourced
    `Decider` actor (warm hydrated state, optimistic concurrency re-hydration,
    configurable terminal behavior, deterministic `Receive` testability, and
    optional event fan-out), supervised catch-up `Projection` actor (keyed timer
    polling, immediate wake, exponential backoff, failure limits, status query,
    and graceful stop), and `Reactor` actor handler.
  - `moonrockz/moon-lander-eventing/hosting`: `EventingScope` (`with_eventing`)
    built on `moonrockz/moon-lander-runtime`, `runtime_clock`, `projection_service`
    and `reactor_service` `HostBuilder` integrations, optional startup catch-up,
    coalesced wake signals, graceful batch drain on host stop, and structured
    lifecycle logging.
- Keep all four subpackages 4-target (`wasm`, `wasm-gc`, `js`, and `native`),
  UI-free, Docker-free, and free of standalone `moonbitlang/async`.
- Enforce module and per-subpackage import boundaries in
  `scripts/validate-packages.mbtx` and add the module to workspace versioning,
  the seventeen-library publication allowlist, isolated registry consumer checks,
  and a dedicated `check:eventing` verification task.

No existing public API changes. Applications that do not import
`moonrockz/moon-lander-eventing` keep their current behavior and dependency
graph.

## Capabilities

### New Capabilities

- `eventing-bridges`: shared bridge domain types, error classification, safe
  clock adaptation, retry backoff and failure policies, structured logging
  enrichment, and telemetry observers in `moonrockz/moon-lander-eventing`.
- `eventing-mediator`: mediator `Sender`, `Topic`, middleware, and `Reactor`
  bridges for `moonrockz/eventing` in `moonrockz/moon-lander-eventing/mediator`.
- `eventing-actors`: single-writer `Decider` actors, supervised catch-up
  `Projection` actors, and `Reactor` handlers over `moonrockz/moon-lander-actors`
  in `moonrockz/moon-lander-eventing/actors`.
- `eventing-hosting`: hosted catch-up projection and reactor service lifecycle,
  `EventingScope`, `runtime_clock`, wake signaling, graceful drain, and host
  failure policy over `moonrockz/moon-lander-hosting` and
  `moonrockz/moon-lander-runtime` in `moonrockz/moon-lander-eventing/hosting`.

### Modified Capabilities

- `framework-modules`: expand the framework module set to thirteen modules with
  `moonrockz/moon-lander-eventing`, add its dependency and subpackage isolation
  rules, extend shared versioning, and permit `pkgs/eventing/hosting` to import
  `moonrockz/moon-lander-runtime`.
- `framework-publication`: expand the release allowlist to seventeen libraries
  and add four-target isolated candidate consumer checks for
  `moonrockz/moon-lander-eventing`.

## Tracking

Owning Epic: `lander-9u3`. Stories: `lander-9u3.1` (tracer bullet, module
scaffold, boundary validator, and root bridge types), `lander-9u3.2` (mediator
bridge), `lander-9u3.3` (actors bridge), and `lander-9u3.4` (hosting bridge,
four-target acceptance, registry checks, docs, and archive). Groups 2 and 3 can
run in parallel after group 1. Story 1 starts once `moonrockz/eventing@0.1.0`
is published on mooncakes.io.

## Impact

- New module `pkgs/eventing` with subpackages `pkgs/eventing/mediator`,
  `pkgs/eventing/actors`, and `pkgs/eventing/hosting`.
- New exact-pinned external dependency: `moonrockz/eventing@0.1.0` in
  `pkgs/eventing/moon.mod` only (no other workspace library module imports it).
- Workspace, validator, and release script updates: `moon.work`,
  `scripts/validate-packages.mbtx`, `scripts/publish.mbtx`,
  `scripts/check-framework-registry.mbtx`, `.config/mise/tasks/check/eventing`,
  `scripts/check-eventing.mbtx`, and `scripts/check.mbtx`.
- New cross-package acceptance suite in `tests/eventing-acceptance/` covering
  all four targets (including `wasm-gc` via `moonrockz/moon-lander-runtime/driver`).
- Documentation updates: `AGENTS.md`, `CODING_STANDARDS.md` Section 7,
  `CONTRIBUTING.md`, `README.md`, package `README.mbt.md` files, and
  `docs/guides/eventing/`.

## Out of scope

- Database-specific `EventStore`, `CheckpointStore`, or `SnapshotStore`
  implementations (such as SQLite or PostgreSQL). Those belong in their own
  standalone adapter modules (`moonrockz/eventing-sqlite`,
  `moonrockz/eventing-postgres`), never in `moon-lander`.
- Distributed cluster sharding, distributed actor registries, or leader election
  protocols (such as PostgreSQL advisory locks or LISTEN/NOTIFY wiring).
- Transactional outbox tables or distributed two-phase commit between an
  `EventStore` and in-process mediator or actor topics.
- Re-exporting or vendoring `moonrockz/eventing` core primitives (`Decider`,
  `View`, `Reactor`, `EventStore`) under new wrapper names; callers import
  `moonrockz/eventing` types directly.
- Adding `moonrockz/moon-lander-eventing` to the `moonrockz/moon-lander`
  umbrella module; the module stays opt-in like `hubs` and `plugins`.
- User interface components, dashboards, or Docker-dependent test harnesses.
