# Focused mode (opt-in, one capability)

`Focused` mode is between `Rapid Prototyping` and `Strict`. Use it to implement or
harden one capability with full unit, limit, law and acceptance rigor, on each target
of the capability, without the process, browser and registry checks of the workspace.

All rules in `.agents/skills/test-director/references/non-negotiables.md` apply.

## Entry rule

Enter `Focused` mode only when the user asks for it in words and names the
capability, or confirms the capability that you name. Examples:

- "focused mode on the runtime"
- "test only the mediator, skip the full check for now"

Never infer this mode from the size of a task or from time pressure. Without the
signal, stay in `Strict`.

## What to say

In each status report in `Focused` mode, state:

1. **Mode:** `Focused`
2. **Capability:** the packages, suites and check task in scope
3. **Checks run:** the exact commands and targets, with their results
4. **Checks deferred:** each check that waits for graduation

## Required checks in the capability

`Focused` mode does not relax rigor inside the capability.

1. **Warnings denied on each target of each package:**
   ```shell
   mise exec -- moon check <path>... --deny-warn --target all
   ```
2. **The full tests of each package**, with no `-f` filter:
   ```shell
   mise exec -- moon test <path>... --target <target>
   ```
   Each rule of a smart constructor has a test on each side of the limit.
3. **The property tests and the acceptance suites** of the capability, on each of
   their targets.
4. **The check tasks of the capability** in the table below, on all of their
   targets:
   ```shell
   mise run check:<area>
   ```
   For the runtime, mediator, actors, eventing, logging and sigstore, the task also fails a
   target leg with zero tests. For each other capability, read the test count of
   each run: zero is a failure.
5. **Scoped validators** when they apply: `mise exec -- openspec validate --all
   --strict` after a change in `openspec/`, `mise run test:scripts -- <name>.mbtx`
   after a change of a script, and the `check:<name>` task of a changed generator.

## Capabilities

| Capability | Packages | Suites | Check task | Deferred until `Strict` |
| --- | --- | --- | --- | --- |
| Runtime | `pkgs/runtime`, `pkgs/runtime/kernel`, `pkgs/runtime/driver` (no tests of its own: `tests/runtime-drivers` runs it) | `tests/runtime-conformance`, `tests/runtime-probe`, `tests/runtime-drivers` | `mise run check:runtime` | The mediator and actor suites that use the runtime, `mise run check` |
| Mediator | `pkgs/mediator`, `pkgs/mediator/async` | `tests/mediator-acceptance`, `tests/mediator-async-acceptance`, `tests/mediator-composition-acceptance` | `mise run check:mediator` | `check:framework-registry`, `mise run check` |
| Actors | `pkgs/actors`, `pkgs/actors/runtime` | `tests/actors-acceptance` | `mise run check:actors` | `check:signalr` when hubs use the change, `mise run check` |
| Eventing | `pkgs/eventing`, `pkgs/eventing/mediator`, `pkgs/eventing/actors`, `pkgs/eventing/hosting` | `tests/eventing-acceptance` | `mise run check:eventing` | `check:framework-registry`, `mise run check` |
| Logging | `pkgs/logging`, `pkgs/logging/formatting`, `pkgs/logging/rolling`, `pkgs/logging-hosting-async` | `tests/logging-acceptance` | `mise run check:logging` | `check:logging-sinks` (child processes), `mise run check` |
| Configuration | `pkgs/config` and its packages | `tests/config-acceptance`, `tests/binding-acceptance`, `tests/config-conventions-acceptance`, `tests/config-conventions-laws`, `tests/config-conventions-preset`, `tests/config-profiles` | `mise run check:config`, `mise run check:formats` | `test:node-adapter`, `test:browser`, `check:formats-registry` |
| Hosting | `pkgs/hosting`, `pkgs/hosting/argparse`, `pkgs/lander` | `tests/hosting-argparse-acceptance`, `tests/hosting-config-acceptance`, `tests/hosting-morphir-acceptance`, `tests/lander-acceptance` | `mise run check:embedded` | `check:console`, `check:moonrun-host` (real signals and children) |
| Notebooks | `pkgs/notebooks` and its packages | `tests/nbformat-acceptance`, `tests/nbformat-laws`, `tests/notebooks-acceptance`, `tests/notebooks-laws` | None; run the suites on each of their targets | `check:framework-registry` |
| OpenRPC | `pkgs/openrpc` and its packages | `tests/openrpc-acceptance` | `mise run check:openrpc` | `qualify:openrpc`, `check:openrpc-registry` |
| Sigstore | `pkgs/sigstore` and its internal packages | The package tests | `mise run check:sigstore`, `mise run check:sigstore-assets` | `check:framework-registry` |
| SignalR and hubs | `pkgs/signalr`, `pkgs/hubs` | `tests/signalr-contract`, `tests/signalr-scenarios` | None; run the package tests on each of their targets | `check:signalr` (.NET and `@microsoft/signalr`), `check:signalr-smoke` |
| Plugins | `pkgs/plugins` and its packages | `tests/plugins-conformance`, `tests/plugins-wasm`, `tests/plugins-hosting-acceptance` | `mise run check:plugin-guests`, `mise run check:plugin-abi` | `check:plugins` (Zig and native hosts) |
| Moonx | `pkgs/moonx` | The package tests | `mise run check:moonx-runtime`, `mise run check:moonx-drift` | `check:moonx`, `check:moonx-retained` |

A capability that is not in the table needs the user's confirmation of its packages,
suites and check task before you start.

## Deferred checks

`Focused` mode defers these until graduation:

- The workspace run (`mise run test`) and the full gate (`mise run check`)
- Checks that start child processes or read real signals: `check:console`,
  `check:moonrun-host`, `check:logging-sinks`, `check:plugins`
- Browser checks: `test:browser`, `test:browser-zig`
- Compatibility with other runtimes: `check:signalr`, `check:signalr-smoke`
- Registry consumers: `check:formats-registry`, `check:openrpc-registry`,
  `check:framework-registry`
- The docs site: `test:site`, `check:site`

One of these is not deferred when it is the capability itself.

## Graduation checklist (`Focused` to `Strict`)

Complete each item that applies before you push to a pull request, merge, or tick a
task:

- [ ] Regenerate each generated file that the change affects.
- [ ] Format with `mise run format`.
- [ ] Pass `mise run lint` and `mise run validate`.
- [ ] Pass `mise run check`.
- [ ] Pass each check of the changed area that `mise run check` does not run. See
      `strict-mode.md`.
- [ ] Review the full diff against `.agents/skills/code-review/SKILL.md`.
- [ ] State in the report that verification graduated to `Strict`, and name each
      check that did not run on your system.
