# Tasks: Run the timeout and topic operations of the async mediator on wasm-gc

## 1. The operations on wasm-gc

Bead: lander-5pr (spike). Make the story bead after the approval of the change.

- [x] 1.1 Spike: give `stop_if_cancelled`, the handler runner of `publish_concurrent` and the time limit of `timeout` a second definition for wasm-gc, and put the target condition on the import of `moonbitlang/core/async`. Verify that `moon check` gives no warning on wasm, wasm-gc, js and native, and that the `warnings` override of `pkgs/mediator/async/moon.pkg` is gone.
- [x] 1.2 Add the wasm-gc tests of the spec scenarios to `tests/mediator-composition-acceptance`, in the embedded host. Verify with `mise run check:mediator` that the wasm-gc leg runs them and that the legs of wasm, js and native are unchanged.
- [x] 1.3 Require each public operation on all four targets: in the scratch consumer of `scripts/check-mediator.mbtx`, replace the probes that required a compile failure of `timeout` and `topic` on wasm-gc with one probe that must check with `--deny-warn` on each target, and add the topic operations to the four-target probe of `tests/mediator-composition-acceptance`. Verify with `mise run test:scripts -- check-mediator.mbtx` and `mise run build`.
- [ ] 1.4 Describe the operations on wasm-gc in `pkgs/mediator/async/README.mbt.md`. Verify with `mise run format`, `mise run check` and `mise exec -- openspec validate --all --strict`.

## Workflow follow-up

- Follow AGENTS.md for review, archive, tracker closure and release approval.
