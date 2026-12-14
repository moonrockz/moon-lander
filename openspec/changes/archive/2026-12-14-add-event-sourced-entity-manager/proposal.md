# Proposal

## Why

Mission Control starts one DeciderActor for each session. Its registry waits for journal reads during startup, so a slow stream can delay unrelated sessions, and each application must coordinate activation and shutdown itself.

## What Changes

- Add an opt-in, scoped entity manager in the Eventing actor bridge. Share one activation per stream and let independent streams recover concurrently.
- Route typed commands and queries by stable identity. Support safe idle retirement, explicit shutdown and recovery with existing stores and snapshots.
- Host optional projection and archive maintenance with bounded work, explicit progress and cancellation. Keep storage, publication and retention decisions with the caller.

## Capabilities

### New Capabilities

- `eventing-entities` — Activate, route to and retire event-sourced entities within a scope.
- `eventing-maintenance` — Run projection and archive work supplied by a host under an explicit lifecycle.

### Modified Capabilities

None. Existing DeciderActor, projection and runtime behavior stays available.

## Tracking

Epic: `lander-cp3` (stories `lander-cp3.1`, `lander-cp3.2`, `lander-cp3.3`). Coordinate with `moonrockz/eventing` change `add-git-journal-and-archives` and `moonrockz/mission-control` change `add-workflow-ledger` (`moonbase-1yb`). The first entity story can use the existing in-memory store independently.

## Impact

Extend `moonrockz/moon-lander-eventing/actors` and `/hosting` on all four targets. Keep the base actor and runtime modules independent of Eventing. Applications provide store adapters. Publish examples and generated interfaces with implementation.

Out of scope are cross-process ownership, distributed leases, general actor routing, worker pool changes, direct Git or database access, application vocabulary and changes to mailbox storage.
