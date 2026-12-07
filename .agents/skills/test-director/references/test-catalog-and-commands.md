# Test catalog and commands

This reference gives the test suites of Moon-Lander, their targets, the hooks and
the exact commands. Its sources are `.config/mise/tasks/`, `scripts/*.mbtx`,
`lefthook.yml`, `.github/workflows/ci.yml`, `tests/README.md` and `tests/*/moon.pkg`.
`tests/README.md` describes many of the suites in more detail, but not each one.
When this file and a `moon.pkg` disagree on targets, the `moon.pkg` wins: correct
this file.

## How `moon test` behaves

- `moon test <path>` runs only the package at that path, not its sub-packages. Give
  each package, or use `mise run test`, which finds each package of `moon.work`.
- `moon test` exits with 0 when a package has no test entry for a target, and the
  workspace run skips a package that does not support a target. The area checks
  below fail such a leg for their paths.
- An `async test` has no wasm-gc entry. A suite that must run on wasm-gc runs its
  scenarios under a driver of `moonrockz/moon-lander-runtime/driver`, or in the
  embedded host.
- `moon test` of a package does not include `.mbtx` files. `mise run test:scripts` is
  the test runner of the task scripts, on the wasm backend.
- Give a path to `moon check` and `moon test`, for example `pkgs/runtime`, not a
  module name.

## Commands

| Need | Command |
| --- | --- |
| Check one or more packages with warnings denied | `mise exec -- moon check <path>... --deny-warn --target all` |
| Test one package on one target | `mise exec -- moon test <path> --target <target>` |
| Test one package on each of its targets | `mise exec -- moon test <path> --target all` |
| Run the tests that match a name | `mise exec -- moon test <path> --target <target> -f "*<pattern>*"` |
| Accept changed snapshots after you read the difference | `mise exec -- moon test <path> --target <target> -u` |
| Test the workspace on one target | `mise run test -- <target>` |
| Test the workspace on four targets | `mise run test` |
| Test one task script | `mise run test:scripts -- <name>.mbtx` |
| Test all task scripts | `mise run test:scripts` |
| Run the check of one area | `mise run check:<area>` (add `-- <target>...` where the task takes targets) |
| Format | `mise run format` |
| Lint, and write the generated interfaces | `mise run lint` |
| Validate the workspace, versions, publication list and guides | `mise run validate` |
| Validate OpenSpec | `mise exec -- openspec validate --all --strict` |
| The full gate | `mise run check` |
| List each task | `mise run list-tasks` |

## Hooks and CI

| Stage | Runs |
| --- | --- |
| pre-commit | `mise run lint:moonbit -- --staged`. It fails when a MoonBit input is untracked or has unstaged changes |
| pre-push | `mise run lint`, `mise run validate`, `mise run test` |
| CI on a pull request | The jobs of `.github/workflows/ci.yml`. `ci-ok` is the aggregate check |
| Release workflow | `mise run check`, the shared-version check, packaging, publication and the published gates |

## Area checks

Each task runs the test paths of its area on each target and requires a test count
above zero. No other area has such a task.

| Task | Test paths | Targets |
| --- | --- | --- |
| `check:runtime` | `pkgs/runtime/kernel`, `tests/runtime-conformance`. It also compiles `tests/runtime-probe` with warnings denied on each target, checks that the wasm-gc build of `pkgs/runtime` holds no core async package, and runs the programs of `tests/runtime-drivers` on wasm-gc | All four |
| `check:mediator` | `pkgs/mediator`, `pkgs/mediator/async`, `tests/mediator-acceptance`, `tests/mediator-async-acceptance`, `tests/mediator-composition-acceptance` | All four; the async-test suite on wasm, js and native |
| `check:actors` | `pkgs/actors`, `pkgs/actors/runtime`, `tests/actors-acceptance` | All four; the runtime package tests on wasm, js and native |
| `check:eventing` | `pkgs/eventing`, `pkgs/eventing/mediator`, `pkgs/eventing/actors`, `pkgs/eventing/hosting`, `tests/eventing-acceptance` | All four |
| `check:logging` | `pkgs/logging`, `pkgs/logging/formatting`, `pkgs/logging/rolling`, `pkgs/logging-hosting-async`, `tests/logging-acceptance` | All four |
| `check:sigstore` | `pkgs/sigstore` and its internal packages | All four |

## Suites

### Acceptance

| Suite | Scope | Targets |
| --- | --- | --- |
| `tests/actors-acceptance` | The actor scenarios: receive, admission, requests, close, children, services, topics | All four |
| `tests/binding-acceptance` | Typed configuration binding | All four |
| `tests/config-acceptance` | Merge, helpers and a complete pure load across the file formats | All four |
| `tests/config-conventions-acceptance` | The Morphir preset: discovery, precedence, members and merge rules | js, native |
| `tests/eventing-acceptance` | Cross-package mediator, actors, and hosting eventing scenarios (`@hosting.run` on wasm/js/native; `run_virtual` on wasm-gc) | All four |
| `tests/hosting-argparse-acceptance` | The argument-first driver, discovery flags and usage reports | js, native |
| `tests/hosting-config-acceptance` | Hosting with configuration | js, native |
| `tests/hosting-morphir-acceptance` | Hosting with the Morphir conventions | All four |
| `tests/lander-acceptance` | The umbrella module | All four |
| `tests/logging-acceptance` | The portable logging scenarios | All four |
| `tests/mediator-acceptance` | Send, publish, failures and middleware of the sync mediator | All four |
| `tests/mediator-async-acceptance` | One `async test` for each `mediator-async` scenario | wasm, js, native |
| `tests/mediator-composition-acceptance` | Sync and async composition, in the embedded host and under a runtime | All four |
| `tests/nbformat-acceptance`, `tests/notebooks-acceptance` | Jupyter and DIB notebooks | js, native |
| `tests/openrpc-acceptance` | The OpenRPC document model | All four |
| `tests/plugins-hosting-acceptance` | The `service-plugins` scenarios that need a host | wasm, js, native |

### Laws

| Suite | Scope | Targets |
| --- | --- | --- |
| `tests/config-conventions-laws` | The preset cases as snapshot tests | All four |
| `tests/nbformat-laws` | Round trips, traversal agreement and cursor navigation | All four |
| `tests/notebooks-laws` | Cross-format observations, cursor paths and normalization | All four |

### Conformance, parity and fixtures

| Suite | Scope | Targets |
| --- | --- | --- |
| `tests/runtime-conformance` | One scenario list for the core engine (wasm, js, native) and the kernel engine (wasm-gc) | All four |
| `tests/runtime-probe`, `tests/runtime-drivers` | The contract names on each target; the blocking driver, the host pump and a composed program | All four; the drivers on wasm-gc |
| `tests/plugins-conformance` | The suite that each plugin kind and transport must pass | All four |
| `tests/plugins-wasm` | The `wasm-plugins` scenarios with embedded guest modules | js, native |
| `tests/plugins-native`, `tests/plugins-workers`, `tests/plugins-mixed-host` | Native plugins, worker programs and a host with both kinds; `check:plugins` | native |
| `tests/config-fixture`, `tests/config-parity`, `tests/config-profiles`, `tests/config-profiles-parity` | Observations that `check:config` compares across targets | All four |
| `tests/formats-default`, `tests/formats-toml`, `tests/formats-custom`, `tests/formats-mix`, `tests/formats-leaky` | Format sets and linked output that `check:formats` and `check:formats-registry` read | All four |
| `tests/lander-driver-program` | An executable that uses the umbrella module with configuration and the argument-first driver | All four |
| `tests/browser-parity`, `tests/browser-parity-reference` | Shared cases that `test:browser` compares with the browser result | All four |
| `tests/signalr-contract`, `tests/signalr-scenarios` | The hub contract and scenarios that `check:signalr` runs against .NET and `@microsoft/signalr` | All four |

### Programs that a task script runs

| Suite | Task | Scope |
| --- | --- | --- |
| `tests/console-host-scenarios`, `tests/console-host-program`, `tests/console-signal-acceptance`, `tests/console-worker-program` | `check:console` | Signals, loops, piped output and timers, with native, Node.js and Bun children |
| `tests/embedded-host-program` | `check:embedded` | Three runs in one instance on wasm and wasm-gc, and no exit import |
| `tests/moonrun-host` | `check:moonrun-host` | The Moonrun driver under Wasmtime and Moonrun |
| `tests/logging-sinks-scenarios`, `tests/logging-sinks-program`, `tests/logging-sinks-acceptance`, `tests/logging-owner-program`, `tests/logging-bridge-worker-program` | `check:logging-sinks` | Console and file sinks with native, Node.js and Bun children |
| `tests/moonx-console-controller` | `check:moonx` | The Windows console controller of the Moonx qualification |
| `tests/signalr-calc-server`, `tests/signalr-hub-program`, `tests/signalr-client-program`, `tests/signalr-js`, `tests/signalr-js-client`, `tests/signalr-dotnet` | `check:signalr`, `check:signalr-smoke` | The compatibility matrix and the stock clients |
| `tests/browser-fixture`, `tests/browser-consumer`, `tests/browser/`, `tests/config-host-esm` | `test:browser`, `test:browser-zig`, `test:node-adapter` | The browser adapter in Chromium, Firefox and WebKit; the js host adapter on Node.js and Bun |
| `tests/registry-consumers`, `tests/openrpc-consumer` | `check:framework-registry`, `check:openrpc`, `check:openrpc-registry` | Consumers outside the checkout, with isolated caches |
| `tests/plugins-wasm-heartbeat`, `tests/plugins-wasm-faults`, `tests/plugins-wasm-missing-export`, `tests/plugins-wasm-unknown-import` | `build:plugin-guests`, `check:plugin-guests` | Guest fixtures on wasm that `tests/plugins-wasm` embeds |
| `tests/plugins-worker-program` | `check:plugins` | The worker program of the native plugin host |
| `tests/assets` | `check:moonx`, `check:moonx-runtime` | Frozen fixtures of the Moonx launcher and runtime; not a package |
| `tests/openrpc-qualification`, `tests/tck` | `qualify:openrpc` | The frozen OpenRPC corpus |
| `tests/getting-started`, `tests/plugins-guide`, `tests/signalr-guide` | `validate:guides` | The code blocks of the user guides |

### Not tests

`tests/actors-bench`, `tests/runtime-bench` and `tests/sigstore-bench` are benchmark
programs. Only the manual `mise run bench:<name>` tasks run them.

## Add a suite

1. Put it under `tests/`, in the unpublished `tests` module, and add a row to
   `tests/README.md` and to this file.
2. When you limit its targets in `moon.pkg`, give the reason in a comment.
3. Add its path to the check script of its area, where the area has one, so a leg
   with zero tests fails.
4. When it needs a process, a browser or a registry, give it a task script that owns
   the lifecycle, a file task in `.config/mise/tasks/`, and a place in
   `scripts/check.mbtx` or in a CI job.
