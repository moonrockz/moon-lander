# Tasks

## 1. Move the framework to `moonbitlang/core/async`

Bead: lander-8vs

- [x] 1.1 Change the imports of all library, test and fixture modules to `moonbitlang/core/async` and remove `moonbitlang/async` from their `moon.mod`. Verify with `mise run test` on wasm, wasm-gc, js and native, and with `mise run test:native-zig`.
- [x] 1.2 Keep the result of a timed-out body in the hosting shutdown and the actor cleanup (design ASYNC-2). Verify that the hosting shutdown-timeout tests and the actor cleanup tests pass on native and js.
- [x] 1.3 Report a member other than `apps/site` that imports `moonbitlang/async`, and remove `moonbitlang/async` from the external-module limit of actors (design ASYNC-3). Add script tests for both sides of each rule. Verify with `mise run test:scripts` and `mise run validate`.
- [x] 1.4 Move `apps/site` to Telescope 0.7.0, which uses Rabbita 0.17.2 and `moonbitlang/async` 0.22.11. Update `apps/site/README.md`. Verify with the site tests and `mise run check`.
- [x] 1.5 Name `moonbitlang/core/async` in `AGENTS.md`, `README.md`, the package READMEs and the code-review skill. Verify that `git grep moonbitlang/async` finds only `apps/site`, the task scripts, the frozen Moonx runtime and archived changes.
- [x] 1.6 Make the Moonx qualification accept only the stock `1.0.0-rc1+3c0520448` toolchain (design ASYNC-4). Verify with the `scripts/check-moonx.mbtx` tests.

## Workflow follow-up

- Archive the change in the same pull request, because it has one task group.
- After the merge, close bead `lander-8vs` with the pull request and the merge SHA.
