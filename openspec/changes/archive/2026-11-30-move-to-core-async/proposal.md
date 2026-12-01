# Proposal

## Why

MoonBit 1.0.0-rc1 has async in its core library (`moonbitlang/core/async`). The
standalone `moonbitlang/async` module does not work with it:

- Version 0.22.5 has its own thread pool. An executable that also uses the core
  runtime does not link (`duplicate symbol definition: _pool`).
- Versions 0.22.6 to 0.22.11 do not validate on wasm-gc.

`moonbitlang/core/async` passes on wasm, wasm-gc, js and native. The owner approved
the move to it on 2026-11-30 (bead `lander-8vs`). The library and test code now
uses it, but some requirements still name the standalone module. Also, nothing
prevents a module from adding the standalone module again.

## What Changes

- Library, test and fixture modules use `moonbitlang/core/async`. No workspace
  member imports the standalone `moonbitlang/async` module, except the unpublished
  docs tool `apps/site`. Telescope needs the standalone module, so `apps/site`
  keeps it at 0.22.11. `mise run validate` fails when another member imports it.
- The actors module imports no external module except `moonrockz/ion`. Before,
  `moonbitlang/async` was also permitted.
- A time limit gives its millisecond count for `moonbitlang/core/async`.
- The stock toolchain that the Moonx qualification accepts is MoonBit
  `1.0.0-rc1+3c0520448`. The qualification refuses `0.10.20+65efd5b93`.
- **BREAKING**: `Subject::from_queue` in `moonrockz/moon-lander-actors/runtime`
  takes a `moonbitlang/core/async/aqueue` queue. The framework modules no longer
  import `moonbitlang/async`. A consumer of config or actors still resolves
  `moonbitlang/async` 0.22.4 through `moonrockz/ion` 0.7.0, but links none of
  its packages: the Ion packages that the framework imports (`ion`, `json`,
  `text`) do not use async. An Ion release on `moonbitlang/core/async` removes it.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `framework-modules`: the dependency direction permits no standalone async module
  outside the docs tool, and the actors module permits only `moonrockz/ion`.
- `time-limits`: the millisecond count is for `moonbitlang/core/async`.
- `moonx-launcher`: the pinned stock toolchain is `1.0.0-rc1+3c0520448`.

## Tracking

Bead `lander-8vs` tracks the move to `moonbitlang/core/async`.

## Impact

- `scripts/validate-packages.mbtx`: a new check for the standalone async module
  and a smaller external-module list for actors.
- All library and test `moon.mod` and `moon.pkg` files, done in the upgrade to
  MoonBit 1.0.0-rc1 on the same branch.
- `apps/site`: Telescope 0.7.0 with Rabbita 0.17.2 and `moonbitlang/async` 0.22.11.
- Consumers of the actors module that pass a queue to `Subject::from_queue`.

Out of scope:

- The frozen async 0.22.5 subset in `pkgs/moonx/runtime/` does not change. It
  must not share an executable with `moonbitlang/core/async`.
- The task scripts keep `moonbitlang/async` 0.22.11. They are not workspace
  members.
- The four retained Moonx snapshot tests that fail on 1.0.0-rc1 need a separate
  decision.
