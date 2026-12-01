# Tasks: Add a Moonrun hosting driver

Status: proposed on 2026-12-01, waiting for owner approval. On approval, create one
beads epic and one story for each group, and write each story ID on the `Bead:`
line of its group. Group 2 starts only after the spike results are in design.html.
Task 4.2 waits for the archive of `add-host-lifecycle`.

## 1. Spike

Bead: (create on approval)

- [ ] 1.1 Build `run.mbt` also for wasm, build the embedded example for wasm, and read its import section; record in design.html (DRV-2) if any import from `moonbitlang/async` stays, and the package plan that follows
- [ ] 1.2 Under `moonx`, run a host with SIGINT and SIGTERM as global cancellation signals; record in design.html (DRV-3) that the stop phase completes protected from cancellation after the root cancellation, that the process then ends by the signal (shell status 130 and 143), and what a second signal does
- [ ] 1.3 Replace `warnings = "-29"` in `pkgs/hosting`, `pkgs/hosting/console` and `pkgs/lander` with `#cfg(any(target=...))` imports (DRV-5); verify `mise run lint` and `mise run check` pass on the four targets
- [ ] 1.4 If 1.1 or 1.2 changes the plan, update the spec and the tasks of groups 2 and 3, and ask the owner before group 2 starts; verify `mise exec -- openspec validate --all --strict`

## 2. Moonrun driver

Bead: (create on approval)

- [ ] 2.1 Build `run` and its async tests on wasm; verify the existing `run` tests pass on wasm under Moonrun with `mise run test`
- [ ] 2.2 Add the package `moonrockz/moon-lander-hosting/moonrun` with `supported_targets = "wasm"`, the driver entry, help and version, the exit through `@env.exit`, and the `finalize` and `completed` callbacks (DRV-1, DRV-4); verify the scenarios of "Moonrun driver on wasm" and "Explicit driver selection" as wasm tests
- [ ] 2.3 Add `SignalKind::Unidentified` with exit code 1, and update every match on `SignalKind` in the workspace; verify the scenarios of "Unidentified signal kind" and `mise run check`
- [ ] 2.4 Add the engine option that turns a root cancellation into a stop request with `Signal(Unidentified)`, set SIGINT and SIGTERM as cancellation signals in the driver, and return from `main` after a signal stop (DRV-3, DRV-4); verify the engine option with a wasm test, and the scenarios of "Signals under Moonrun" in group 3
- [ ] 2.5 Apply the shutdown timeout under the driver; verify the scenarios of "Shutdown timeout under Moonrun" as wasm tests
- [ ] 2.6 Update `pkg.generated.mbti` and `scripts/validate-packages.mbtx` for the new package; verify `mise run validate` and `mise run lint`

## 3. Portability and acceptance

Bead: (create on approval)

- [ ] 3.1 Pin Wasmtime in `.config/mise/config.toml`, and add `scripts/check-moonrun-host.mbtx` with a MoonBit reader of the wasm import section (QUAL-1); verify the scenario of "Portable embedded modules", and that a test module with a `moonbitlang/async` import fails the check
- [ ] 3.2 Add the unpublished acceptance program `tests/moonrun-host` and run it under `moonx` with a policy from the task script, which sends SIGINT and SIGTERM; verify the signal scenarios and that the stop hooks ran
- [ ] 3.3 Add `mise run check:moonrun-host` and its CI job on Linux and macOS (QUAL-2); verify it runs on the pull request and that `ci-ok` depends on it

## 4. Documentation and specs

Bead: (create on approval)

- [ ] 4.1 Document the driver table, the explicit selection, the interim signal limits with their upstream issues, the minimal Moonrun policy and the `moonx` command in the hosting README and the docs site; verify the scenario of "Documented Moonrun policy" through `check:moonrun-host`, and `mise run build:site`
- [ ] 4.2 After `add-host-lifecycle` is archived, add the `host-lifecycle` delta of SPEC-1 ("Driver selection by target", "Stop on wasm and wasm-gc", "Signal identity" and "Second signal stops at once"); verify `mise exec -- openspec validate --all --strict`
- [ ] 4.3 Create a beads issue that tracks the removal of the interim signal limits of DRV-3 when a pinned MoonBit release has a public signal observer (`moonbitlang/async#706`, `moonbitlang/core#5041`); verify that the issue names the exit criteria and the open question about `Unidentified`
- [ ] 4.4 Run `mise run format`, `mise run check` and `mise run check:moonrun-host`; verify all pass

## Workflow follow-up

- Follow AGENTS.md and CONTRIBUTING.md: the pull request of the last group archives the change, after task 4.2; after the merge, close the beads with the PR and merge SHA, close the epic, and sync.
- Tell `add-signalr-hubs` task 5.4 that the driver landed.
- The interim signal limits stay only until the proper fix lands; the issue of task 4.3 owns their removal.
- Ask the owner before a release.
