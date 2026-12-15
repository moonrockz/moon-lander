# Moon-Lander

<p align="center">
  <img src="docs/assets/moon-lander-badge.png" alt="The pink Moonrockz bunny piloting a gold lunar lander above the moon-lander wordmark" width="360" />
</p>

Moon-Lander is an application framework for MoonBit. It has no user interface.

Build an application once and land it on a host. A host can be the web, WebAssembly, or a native process.

[Moonbase](https://github.com/moonrockz/Moonbase) holds the web UI and the Proton desktop shell.

## Choose the configuration parsers you ship

Applications get TOML, YAML, JSON/JSON5 and Ion through the `formats` virtual
package. One override in the executable's `moon.pkg` selects TOML only, with no
application source change. A consumer can also provide its own format set.
Unused parsers can then be omitted from the linked output.

The [format selection guide](pkgs/config/formats/README.mbt.md) shows the builder
code, the TOML-only override, a custom combination, and the MoonBit
virtual-package feature that enables this build-time selection.

## Compose configuration profiles

Opt in to ordered profiles such as `postgres` and `metrics`, with separate
`acme.profile.metrics.toml` files, includes and reusable groups. Profiles load
after environment files and before local overrides. The loaded configuration
records immutable membership for factories, hooks and commands. See the
[profile policy guide](pkgs/config/profiles/README.mbt.md) and the
[discovery guide](pkgs/config/conventions/README.mbt.md#compose-configuration-profiles).

## Development setup

The build setup follows Moonbase and smithy. Install [mise](https://mise.jdx.dev/), then run:

```shell
mise trust
mise install
mise exec -- moon version --all
```

The MoonBit version is pinned in `.config/mise/config.toml`. The mise archive can
omit the core library and `moonx`. If the version check fails or `moonx` is missing,
complete that same installation with the official installer:

```shell
curl -fsSL https://cli.moonbitlang.com/install/unix.sh | \
  MOON_HOME="$(mise where http:moonbit)" bash -s -- "$(mise current http:moonbit)"
```

Then install the hooks and check the workspace:

```shell
mise run hooks:install
mise run browsers:install
mise run check
```

Pre-commit checks formatting and compiler warnings. Pre-push runs lint, workspace
validation, and tests. Local tool overrides belong in
`.config/mise/config.local.toml`, which is gitignored.

Changes to behavior start as OpenSpec changes and are tracked in beads. See
[the contributing guide](CONTRIBUTING.md). [The coding standards](CODING_STANDARDS.md)
give the rules for code, tests and task scripts. [AGENTS.md](AGENTS.md) is the entry
point for coding agents, with their skills in `.agents/skills/`.

## Tasks

Most tasks are MoonBit scripts under `scripts/`, run through `moonx` by mise. Each task
is a file in `.config/mise/tasks/`; `CODING_STANDARDS.md` has the rules.
Run tasks through mise, or run a script directly as `moonx scripts/toolchain.mbtx scripts/<name>.mbtx`.

| Command | Purpose |
| --- | --- |
| `mise run check` | Lint, validate, test the library and task scripts, and build |
| `mise run build` | Build `wasm`, `wasm-gc`, `js`, and `native` |
| `mise run test` | Test all four targets |
| `mise run build -- js --release` | Build a selected target in release mode |
| `mise run test -- native` | Test a selected target |
| `mise run format` | Format the workspace |
| `mise run lint` | Check YAML, MoonBit formatting, compiler warnings, and checked-in `pkg.generated.mbti` interfaces |
| `mise run validate` | Check workspace membership and shared versions |
| `mise run validate:guides` | Check that the code blocks in `docs/guides/` are code that the workspace compiles |
| `mise run test:scripts` | Test the build tooling |
| `mise run check:runtime` | Fail when the runtime kernel or the conformance suite runs zero tests on a target |
| `mise run check:mediator` | Fail when the mediator package or its acceptance suite runs zero tests on a target |
| `mise run check:actors` | Fail when the actor policy root, the actor runtime or the actor acceptance suite runs zero tests on a target |
| `mise run bench:actors` | Run the local actor receive benchmark in release mode. A manual tool: `check`, CI and the release workflow never run it |
| `mise run check:signalr` | Run the SignalR compatibility suite: each Moon-Lander side with ASP.NET Core, the .NET client and `@microsoft/signalr` on .NET 10 and 11, and signal stops (args: `--pair <text>`, `--scenario <id>`). It needs the pinned .NET SDKs |
| `mise run check:signalr-smoke` | Run the stock `@microsoft/signalr` 11.x client in Node.js against the native SignalR hub server and the wasm server under a bind-only Moonrun policy, and the js client in Node.js, Bun and Chromium |
| `mise run build:websocket-adapter` | Bundle the WebSocket adapter of the js SignalR client into `pkgs/signalr/client/` |
| `mise run check:websocket-adapter` | Reject a stale WebSocket adapter bundle without rewriting it |
| `mise run build:plugin-guests` | Build the wasm guest fixtures of the plugin tests and embed their modules in `tests/plugins-wasm/` |
| `mise run check:plugin-guests` | Reject stale embedded guest modules, and fail when a wasm or wasm-gc program can import the wasm plugin support |
| `mise run build:plugin-abi` | Write the C header and the MoonBit layout constants of the native plugin ABI from `pkgs/plugins/abi/abi.zig` |
| `mise run check:plugin-abi` | Reject stale generated ABI files, and run the tests of the Zig plugin package |
| `mise run check:plugins` | Run the C fixture plugins, the worker scenarios and the host with four plugin kinds, link the Zig plugins into a program and run them in the host process and in a worker, and fail when a js, wasm or wasm-gc program can import the native plugin support |
| `mise run check:sigstore` | Fail when the sigstore root package or one of its internal packages runs zero tests on a target |
| `mise run bench:sigstore` | Time one Sigstore bundle verification in release mode on all four targets. A manual tool: `check`, CI and the release workflow never run it |
| `mise run check:logging` | Fail when a portable logging package (root, formatting, rolling, sink settings) or the acceptance suite runs zero tests on a target |
| `mise run check:logging-sinks` | Run console, file, drain and signal scenarios in native, Node.js and Bun children, kill a writer on native and Moonrun, the ESM load, and the isolated logging consumers |
| `mise run check:config` | Run core/profile acceptance, native/js profile files, and compare complete observations on all four targets |
| `mise run check:formats` | Verify parser trimming, linked format overrides and leak rejection on all four targets |
| `mise run check:framework-registry` | Audit all seventeen candidate archives and build isolated registry consumers on supported targets |
| `mise run check:framework-published` | Release-only gate for all seventeen public archives and approved checksums |
| `mise run check:moonx` | Qualify the optional launcher with the primary stock compiler and a real Node-owned host |
| `mise run check:moonx-runtime` | Reconstruct and verify frozen source, patches, licenses and provenance |
| `mise run check:moonx-retained` | Run retained upstream native and Wasm tests sequentially |
| `mise run check:formats-registry` | Package the candidate and verify an isolated registry consumer on all four targets |
| `mise run check:formats-published` | Release-only gate for the public registry candidate on all four targets |
| `mise run check:openrpc-assets` | Verify pinned OpenRPC and draft-07 sources and deliberate asset failures |
| `mise run check:openrpc` | Verify the OpenRPC library and isolated source consumer on all four targets |
| `mise run check:openrpc-registry` | Package the OpenRPC candidate and verify it through a loopback registry consumer on all four targets |
| `mise run check:openrpc-published` | Release gate: verify the published OpenRPC module from the public registry |
| `mise run qualify:openrpc` | Compare the library with independent Ajv and the frozen corpus on all four targets |
| `mise run qualify:openrpc-failures` | Prove that deliberate qualification failures exit nonzero (also run by `test:scripts`) |
| `mise run build:openrpc-artifacts` | Generate the pinned OpenRPC artifact metaschemas from frozen assets |
| `mise run check:openrpc-artifacts` | Reject stale artifact metaschemas and the associated OpenRPC license |
| `mise run build:openrpc-unicode` | Generate portable regex identifier tables from frozen Unicode data |
| `mise run check:openrpc-unicode` | Reject stale identifier tables and the associated Unicode license |
| `mise run build:sigstore-assets` | Generate the pinned Sigstore public-good and GitHub roots and the test fixtures from `pkgs/sigstore/testdata/` |
| `mise run check:sigstore-assets` | Reject a stale Sigstore root or fixture file, or changed test data, without rewriting |
| `mise run build:site` | Build the docs site into `_site/` (args: `--main`, `--tree next` for `_site/next/`, or `--tree <minor>` for `_site/v/<minor>/`) |
| `mise run dev:site` | Build the docs site, serve it at `http://127.0.0.1:4173/moon-lander/` and build it again after a change |
| `mise run check:site` | Check the links of the built `_site/`, or of one tree with `--tree`; an assembled site is checked tree by tree |
| `mise run test:site` | Test the docs site packages and the code highlight step, and run the browser smoke test on the built site (args: `--tree`) |
| `mise run assemble:site` | Add the site assets of the releases to a `next` build and write the versioned site (CI deploy; needs `gh`) |
| `mise run build:node-adapter` | Regenerate the checked-in TypeScript host adapter bundle |
| `mise run check:node-adapter` | Reject a stale host adapter bundle |
| `mise run test:node-adapter` | Test the js host adapter on Node and Bun |
| `mise run browsers:install` | Install the locked Playwright harness and Chromium, Firefox, WebKit; add `-- --with-deps` on Linux |
| `mise run test:browser` | Build the unpublished fixture once and test all three browser engines; `-- --engines chromium,firefox` selects engines |
| `mise run test:browser-zig` | Run the browser suite with zig as the C compiler, as CI does in the Playwright image |
| `mise run test:browser-failures` | Also prove deliberate assertion and unavailable-engine failures propagate |
| `mise run build:browser-fixture` | Generate the spike FFI and build the browser fixture |
| `mise run check:browser-fixture` | Reject a stale generated spike FFI without rewriting it |
| `mise run build:browser-adapter` | Generate the production browser Web API adapter |
| `mise run check:browser-adapter` | Reject stale production browser FFI without rewriting it |
| `mise run test:native-zig` | Test native code using external `moonrockz/zig-cross@0.5.1` |
| `mise run doctor:zig-cross` | Diagnose zig-cross targets without building (args: targets, `--json`) |
| `mise run build:cross` | Run doctor, then build the Linux arm64 programs (args: `full` or `linux-arm64`) |
| `mise run clean` | Remove build artifacts |

## Cross-builds with zig-cross

`moonrockz/zig-cross` compiles MoonBit native code with Zig. The tasks use it
through `moonx` at the version in `scripts/cross-build.mbtx`. The compiler
and Zig versions are pinned in `.config/mise/config.toml`.

Run doctor first. It reads the toolchain and the selected runtime, and does not
build anything:

```shell
mise run doctor:zig-cross -- linux-x64 darwin-arm64 windows-x64
mise run doctor:zig-cross -- --json
```

zig-cross accepts the sync runtime only with stock MoonBit `0.10.17+d971670cd`.
With the primary pin, `ZIG_CROSS_RUNTIME=sync` doctor reports
`ZC_SYNC_UNAVAILABLE`. Stock 0.10.17 does not apply the `#derive(...)` syntax
of the framework code, so `build:cross` has no sync plan for Darwin and Windows
until zig-cross assesses the sync runtime on the primary pin.

The JSON report (`schema_version: 1`) has a status, and findings with stable
codes and next steps. Status `error` exits with 1. In a next step, replace
`zig-cross` with `moonx scripts/toolchain.mbtx moonrockz/zig-cross@<version>`
(for `zig-cross doctor <args>`, `mise run doctor:zig-cross -- <args>` is
enough). Replace example paths such as `fixtures/consumer` with a program of
this workspace, such as `tests/formats-default`.

`mise run build:cross` runs doctor, stops on status `error`, and then builds
the full plan: the full runtime for `linux-arm64`, with the programs in
`programs` of `scripts/cross-build.mbtx` (`tests/console-host-program`, with
hosting, the console signal stub and `moonbitlang/core/async`, and programs without
`moonbitlang/core/async`). It checks the header of each executable. It does not run
them. The arguments `full` and `linux-arm64` select that plan. CI runs
`mise run build:cross -- linux-arm64`: the target that no CI machine builds.
The macOS and Windows jobs build `darwin-arm64` and `windows-x64` natively, and
run the programs.

What a Linux machine can and cannot do, with zig-cross `0.5.1`, Zig `0.17.1`
and MoonBit `1.0.0-rc2+ca74ebe6d`. zig-cross `0.5.1` assesses this toolchain:

| Code | What doctor reports | Result for Moon-Lander |
| --- | --- | --- |
| `ZC_LINUX_NAME_MAX` | Linux targets get `-DNAME_MAX=255` for the MoonBit runtime and `moonbitlang/core/async` C sources | Linux x64 and arm64 build with the full runtime, also `moonbitlang/core/async` and the hosting signal stub. The plan builds only arm64, because the Linux x64 jobs already build and run x64 with gcc and with zig |
| `ZC_DARWIN_VNODE_HEADER` | The wrapper supplies a fallback `sys/vnode.h` when the SDK header is missing | All eight programs in the full plan cross-build to `darwin-arm64` with the full runtime |
| `ZC_WINDOWS_MSVC_RUNTIME` | The full runtime needs MSVC | Build on Windows |
| `ZC_SYNC_UNAVAILABLE` | The sync runtime needs stock MoonBit `0.10.17+d971670cd` | No sync plan until zig-cross assesses the sync runtime on the primary pin |
| `ZC_WINDOWS_OSSTRING` | A cross-built Windows program can read arguments, environment variables and paths wrongly | Do not ship or trust a cross-built Windows program ([moon#2320](https://github.com/moonbitlang/moon/issues/2320)) |

To check the Darwin build of the console host, including `moonbitlang/core/async`,
run `moonx scripts/toolchain.mbtx moonrockz/zig-cross@0.5.1 build darwin-arm64 -- tests/console-host-program`
on Linux. This checks the executable header. CI runs the native legs of
`check:console`, `check:config` and `check:formats` on macOS and Windows to
verify runtime behavior. Windows also runs `mise run test -- native` with MSVC.

Before you change the zig-cross pin, a runtime
mode or the CI cross-build job, run doctor on Linux and macOS. Record the codes
in the pull request. Change the pin in `scripts/cross-build.mbtx`, this file
and the `doctor:zig-cross`, `test:native-zig` and `test:browser-zig` task
files together. `mise run test:scripts` fails
when a `moonrockz/zig-cross@<version>` reference differs from the pin of the
script. Also update the assessed versions above.

## Layout and current scope

- `moon.mod` holds the shared version, currently `0.25.0`.
- `moon.work` lists the workspace members.
- `pkgs/core/` contains [`moonrockz/moon-lander-core`](pkgs/core/README.mbt.md),
  imported as `@lander_core`: the shared domain types `AppName` and `TimeLimit`.
- `pkgs/logging/` contains
  [`moonrockz/moon-lander-logging`](pkgs/logging/README.mbt.md), imported as
  `@logging`: the bring-your-own `Logger` trait, structured log events with
  message templates, and the built-in loggers.
- `pkgs/diagnostics/` contains
  [`moonrockz/moon-lander-diagnostics`](pkgs/diagnostics/README.mbt.md): the
  zero-dependency shared diagnostics module (`span`, `location`, core
  diagnostics/policy/bag, `render`, and `json` for canonical JSON/JSONL, LSP
  3.17/MEP and SARIF 2.1.0) on all four targets.
- `pkgs/runtime/` contains
  [`moonrockz/moon-lander-runtime`](pkgs/runtime/README.mbt.md), imported as
  `@runtime`: the async runtime contract of the framework. The root package is
  `moonbitlang/core/async` on native, js and wasm, and the same names on a
  MoonBit-only scheduler kernel on wasm-gc. `kernel` holds the scheduler
  (all four targets), and `driver` holds the wasm-gc drivers.
- `pkgs/config/` contains
  [`moonrockz/moon-lander-config`](pkgs/config/README.mbt.md), imported as
  `@config`. The configuration core is the module root. `parsers/<name>` holds
  the format parsers, the `formats` virtual package selects the linked parsers,
  and `conventions`, `host` and `browser` hold discovery and the host adapters.
  `adapters/` holds the TypeScript adapters.
- `pkgs/logging/` also holds the pure `formatting` package (UTC timestamps, the
  Literate console, text and JSON Lines layouts) and the pure `rolling` package
  (file names, rolling plans and retention), on all four targets.
- `pkgs/mediator/` contains
  [`moonrockz/moon-lander-mediator`](pkgs/mediator/README.mbt.md), imported as
  `@mediator`, and the async mediator `moonrockz/moon-lander-mediator/async`
  (`@mediator_async`).
- `pkgs/logging-hosting-async/` contains the optional
  [`moonrockz/moon-lander-logging-hosting-async`](pkgs/logging-hosting-async/README.mbt.md):
  typed sink settings and reports at the root (all four targets), and bounded
  console and rolling file sessions in `runtime` (native, and js on Node.js and
  Bun). `adapters/node/` holds its TypeScript adapter. It imports core, logging
  and `moonbitlang/core/async`, never config or hosting.
- `pkgs/actors/` contains the optional
  [`moonrockz/moon-lander-actors`](pkgs/actors/README.mbt.md): local typed actors.
  The portable policy types are at the root, imported as `@policy` (all four
  targets). The actor runtime is in `runtime`, imported as `@actors` (wasm, js
  and native). It imports only core, `moonbitlang/core/async` and `moonrockz/ion`,
  with only the `moonrockz/ion/ion` package from Ion. It never imports logging,
  config, mediator or hosting.
- `pkgs/hosting/` contains
  [`moonrockz/moon-lander-hosting`](pkgs/hosting/README.mbt.md), imported as
  `@hosting`: the host builder, hosted services and `run`, the native console
  signal stub in `console`, and the opt-in logging bridge in `logging`, which
  drains a logging session before the console driver ends the process.
- `pkgs/lander/` contains the `moonrockz/moon-lander` library, imported
  as `@lander`: the `cli` entry, the re-exports, and `version()`, which provides a
  build and test smoke check.
- `pkgs/moonx/` contains the optional
  [`moonrockz/moon-lander-moonx`](pkgs/moonx/README.mbt.md): immutable portable
  process/payload plans and a Wasm/native driver with an isolated frozen runtime.
  It owns original POSIX signal forwarding and private Node payload cleanup.
  Stock Windows Moonrun delivers Ctrl-C as Ctrl-Break with genuine Node-host
  Quit/131; the guide documents this limitation and full parent status. The
  [public `/launch` command](pkgs/moonx/launch/README.md) is a thin driver caller;
  application result schemas stay application-owned. No other framework module
  imports it, and its executable must not mix with canonical async.
- `pkgs/notebooks/` contains [`moonrockz/notebooks`](pkgs/notebooks/README.md),
  migrated from Moonbase with its existing module name and package paths. It
  provides immutable Jupyter and DIB models, codecs, metadata, typed cursors
  and shared traversal, with runnable usage guides for all four targets.
- `pkgs/openrpc/` contains the [`moonrockz/openrpc`](pkgs/openrpc/README.mbt.md)
  document library: typed OpenRPC 1.3.2/1.4.x and draft-07 models, exact JSON,
  source-preserving reading and edits, explicit reference resolution, profiled
  validation and canonical writing. Its requirements are in
  `openspec/specs/openrpc-documents/` and `openspec/specs/openrpc-rollout/`;
  Smithy consumes the published `0.2.0`.
- `pkgs/sigstore/` contains [`moonrockz/sigstore`](pkgs/sigstore/README.mbt.md),
  imported as `@sigstore`. It verifies Sigstore bundles and GitHub artifact
  attestations against a trusted root, a publisher identity policy and a given
  time, on all four targets. It does no network, file or clock I/O. It embeds
  the pinned Sigstore public-good root and the root of GitHub's Sigstore
  instance, so it verifies public-repository, private-repository and
  immutable-release attestations. DER, X.509, ECDSA, SCT, RFC 3161 and
  transparency-log checks are internal packages. Like `moonrockz/openrpc`, it is
  not a framework layer: it imports `moonbitstack/mooncrypt` and no Moon-Lander
  module. Its requirements are in `openspec/specs/sigstore-bundle-verification/`,
  `openspec/specs/sigstore-signed-timestamps/`, `openspec/specs/sigstore-trusted-root/`
  and `openspec/specs/sigstore-identity-policy/`.
- `pkgs/signalr/` contains [`moonrockz/signalr`](pkgs/signalr/README.mbt.md),
  imported as `@signalr`. It gives wire compatibility with the ASP.NET Core
  SignalR hub protocol: the protocol domain types, `HubValue` and `Codec[T]`
  with the System.Text.Json defaults of SignalR, the hub messages and the pure
  protocol state machine on all four targets, the hub server
  (`moonrockz/signalr/server`) on native and on wasm under Moonrun, and the typed
  client (`moonrockz/signalr/client`) on native and js. It imports no Moon-Lander module and no external module.
- `pkgs/hubs/` contains [`moonrockz/moon-lander-hubs`](pkgs/hubs/README.mbt.md),
  the optional framework module for SignalR hubs: typed handlers of a contract,
  addressing of connections, groups and users, a recorder for unit tests, the
  groups actor, and a hub server as a host service. The
  [SignalR guides](docs/guides/signalr/index.md) build a chat step by step.
- `pkgs/plugins/` contains [`moonrockz/moon-lander-plugins`](pkgs/plugins/README.mbt.md),
  the optional framework module for service plugins: one contract for a hosted
  service, its message encoding, a pure session with the call order and the failure
  rules, plugins in MoonBit code, in WebAssembly modules and in linked native
  libraries (Zig, C or another C ABI language, with a generated C header and a Zig
  build package), plugins of each kind in worker processes, a guest package for
  MoonBit modules, and `plugin_service` for a host. The
  [plugin guides](docs/guides/plugins/index.md) write a plugin and run it in each kind.
- `pkgs/eventing/` contains [`moonrockz/moon-lander-eventing`](pkgs/eventing/README.mbt.md),
  the optional framework module that bridges `moonrockz/eventing` into Moon-Lander across
  all four targets (`wasm`, `wasm-gc`, `js`, and `native`): root bridge domain types,
  policies and observers, plus isolated `mediator`, `actors`, and `hosting` bridge
  subpackages. See [the eventing guide](docs/guides/eventing/index.md).
- `apps/site/` is the unpublished docs site tool `moonrockz/moon-lander-site`. It
  builds the static site at `https://moonrockz.github.io/moon-lander/` with
  `moonrockz/telescope@0.7.1`. It owns the Moon-Lander landing page and content adapters.
- `tests/` is an unpublished workspace module containing the notebook acceptance
  suites and property laws. See [the test guide](tests/README.md) for focused runs.
- `openspec/` holds the requirements (`specs/`) and the changes in progress
  (`changes/`). The hosting and configuration framework is proposed there.
- `.config/mise/config.toml` pins the tools; `.config/mise/tasks/` holds the tasks.
- `.github/workflows/ci.yml` checks lint, validation, builds, tests, task scripts,
  zig builds and cross-builds. The `ci-ok` job is the aggregate check for branch
  protection.

The application model, command and service lifecycle, and CLI are proposed in
`openspec/changes/` and are not implemented yet. The configuration file host
adapters are implemented. No UI packages are included. One exception: the
unpublished docs tool `apps/site` can use Rabbita. No other module can import it,
and the published library stays UI-free. CI has read-only permissions. `.github/workflows/release.yml`
publishes releases.

## Releases

The `0.25.0` release adds [device authorization](pkgs/core/device/README.mbt.md)
and [optional credential storage](pkgs/config/credentials/README.mbt.md).
Install `moonrockz/moon-lander-core@0.25.0` for the grant and polling logic.
Add `moonrockz/moon-lander-config@0.25.0` to use the native platform store.

The `0.24.0` release publishes `moonrockz/moon-lander-diagnostics` for the
first time (zero-dependency spans, locations, diagnostic models, terminal
rendering, and JSON/JSONL/LSP/SARIF codecs on all four targets) and extends
`moonrockz/moon-lander-eventing` with a scoped `EntityManager` in `actors` and
bounded `maintenance_service` / `archive_service` jobs in `hosting`. Install
them with `moon add moonrockz/moon-lander-diagnostics@0.24.0` and
`moon add moonrockz/moon-lander-eventing@0.24.0`.

The `0.23.0` release adds `moonrockz/moon-lander-actors/coordination` on all
four targets for bounded typed `scatter_gather` and `map_reduce` with `All`,
`FirstSuccessful`, `Quorum` and `BestEffort` completion policies, and extends
`moonrockz/moon-lander-actors/workers` with `ServiceDirectory`,
`ProgressivePool`, opt-in `RetryPolicy::Idempotent` and optional
`HeartbeatSpec`. Install it with `moon add moonrockz/moon-lander-actors@0.23.0`.

The `0.22.0` release adds `moonrockz/moon-lander-actors/workers` on all four
targets for local actor routing, per-slot supervised worker pools, elastic
membership with rendezvous hashing, `FirstAvailable` readiness-based dispatch,
bounded admission and end-to-end request deadlines. Install it with
`moon add moonrockz/moon-lander-actors@0.22.0`.

The `0.21.0` release adds `moonrockz/moon-lander-core/authorization` on all
four targets. Install it with `moon add moonrockz/moon-lander-core@0.21.0`.
The [authorization guide](pkgs/core/authorization/README.mbt.md) shows how to
check the caller's scopes, grants and target resource before a protected operation.

The `0.20.0` release publishes `moonrockz/moon-lander-eventing` for the first time,
bridging `moonrockz/eventing@0.1.0` deciders, projections and reactors into Moon-Lander's
mediator, actors and hosting layers on all four targets, and adds four-target bounded
async logging sessions and opt-in browser console logging (`js` and `wasm-gc`). See
[the eventing guide](docs/guides/eventing/index.md) and
[the browser logging guide](pkgs/logging-hosting-async/browser/README.mbt.md).

The `0.19.0` release publishes `moonrockz/moon-lander-runtime` for the first time. It
gives one async contract on four targets: `moonbitlang/core/async` on native, js and wasm,
and a scheduler kernel with drivers on wasm-gc. The async mediator and the actor runtime
now wait and run concurrent work on wasm-gc. See
[the runtime guide](docs/guides/runtime/index.md) and
[the runtime module](pkgs/runtime/README.mbt.md).

The `0.18.0` release publishes `moonrockz/moon-lander-plugins` for the first time. A
hosted service can run a plugin in MoonBit code, a WebAssembly module, a linked native
library in Zig or C, or a worker process. See
[the plugins guide](pkgs/plugins/README.mbt.md),
[the wasm plugin guide](pkgs/plugins/wasm/README.mbt.md),
[the native plugin guide](pkgs/plugins/abi/README.mbt.md) and
[the worker guide](pkgs/plugins/process/README.mbt.md).

The `0.17.0` release writes log files on wasm, locks them with the process on native
and wasm, and adds timers, schedules and a test clock to
`moonrockz/moon-lander-actors`. See
[the log runtime guide](pkgs/logging-hosting-async/runtime/README.mbt.md) and
[the actor runtime guide](pkgs/actors/runtime/README.mbt.md).

The `0.16.0` release completes the batteries-included `@lander` host defaults
(`cli`, `Program`, `run_app`, `StandardFlags`), returns
`moonrockz/moon-lander-hosting` to upstream `moonbitlang/core/argparse`, and
adds logging category routing, dynamic level switches, context enrichment, and
declarative logging configuration binding. See
[the `@lander` guide](pkgs/lander/README.mbt.md) and
[the logging configuration guide](pkgs/hosting/logging/config/README.mbt.md).

The `0.15.0` release adds a JSON nesting depth limit (`DepthLimit`, default 64 levels)
and stack-safe iterative `HubValue` JSON conversion to `moonrockz/signalr`. See
[Production](docs/guides/signalr/production.md#limits).

The `0.14.0` release lets one program serve a web page and its SignalR hub from one
origin. See [Connect a client](docs/guides/signalr/clients.md#serve-the-page-from-the-hub-server).

The `0.13.0` release adds SignalR hubs in two new libraries, `moonrockz/signalr` and
`moonrockz/moon-lander-hubs`, and a host driver for wasm under Moonrun. Start with
[the SignalR guides](docs/guides/signalr/index.md).

The `0.9.0` release adds the optional Moonx parent launcher with typed process
plans, private Node payloads and completion after cleanup. POSIX preserves
original SIGINT/SIGTERM. Stock Windows Moonrun delivers Ctrl-C as Ctrl-Break,
with genuine Node-host Quit/131 and the original parent cause and status.
See the [launcher guide](pkgs/moonx/GUIDE.md). Run its public command with
`moonx moonrockz/moon-lander-moonx/launch@0.9.0 --json --help`.

The `0.8.0` release adds the optional typed actors module, notebook virtual file
trees and DIB/Jupyter source conversion. It also adds the branded Telescope docs
site and landing page. Actors are the tenth published library; their runtime
supports wasm, JavaScript and native. See the [actors guide](pkgs/actors/README.mbt.md)
and [notebook conversion guide](pkgs/notebooks/conversion/README.mbt.md).

The `0.7.3` patch adds optional completion reporting to console and logging
bridge entry points. The `0.7.2` patch makes async sender and basic middleware
composition portable to wasm-gc, including non-suspending sends under the embedded
host. See the [async mediator guide](pkgs/mediator/async/README.mbt.md).

The `0.7.1` patch adds enclosing signal probes and real hosted session shutdown
to the console logging bridge. See the [bridge guide](pkgs/hosting/logging/README.mbt.md).

The `0.7.0` release adds opt-in layered workspace discovery, enclosing-host
shutdown controls, lossless DIB source mode and named-object JSON logging.

The `0.6.0` release published all seven framework modules to mooncakes.io,
alongside notebooks and OpenRPC, with exact shared-version dependencies.

The `0.5.0` release adds console and rolling file logging: the optional
`moonrockz/moon-lander-logging-hosting-async` module and the host bridge that
drains the logs before the process ends. The `0.4.0` release splits the framework into six modules, adds the
application host (`moonrockz/moon-lander-hosting`) and the logging module, and
types the configuration file-tree paths. The `0.3.0` release changes the mediator publish policy (every handler runs,
then one `PublishFailed`) and adds the async mediator to the
framework module; it is the first release with a docs site asset. The `0.2.0`
release adds `moonrockz/openrpc`, a portable OpenRPC document library. The `0.1.0` release moved `moonrockz/notebooks` here and added MIME
queries, runtime cell capability inspection, and Ion-backed metadata. See
[the changelog](CHANGELOG.md) for details and API migration notes.

Release versions are shared across workspace members. The framework modules
listed above, `moonrockz/notebooks`, `moonrockz/openrpc`, `moonrockz/sigstore` and
`moonrockz/signalr` are in the publication allowlist of eighteen libraries and publish
to mooncakes.io. `moonrockz/signalr` and `moonrockz/moon-lander-hubs` are public from
`0.13.0` on. Install a module at an exact version,
for example `moon add moonrockz/moon-lander@0.25.0`. The workspace root, docs site, `tests`
and generated consumers are private and excluded by the publication allowlist.
GitHub releases identify the source commit with a `vX.Y.Z` tag.

Releases run in GitHub Actions, never from a workstation. Prepare a release
pull request that sets the version with `scripts/versions.mbtx set X.Y.Z` and
adds the `## X.Y.Z` section to `CHANGELOG.md`. The Release workflow dry-runs
its checks on that pull request. Merging it to `main` is the owner's approval:
the workflow then runs the full check, publishes the public modules with the
`MOONCAKES_USER_TOKEN` organization secret, verifies all eighteen published archives against approved checksums, runs isolated
registry consumers and the format override checks on supported targets, and creates the GitHub
release. See [the contributing guide](CONTRIBUTING.md).

Each GitHub release from `0.3` on carries the docs site of its minor line as the
asset `site-<minor>.tar.gz`. The Release workflow builds it through
`.github/workflows/site-asset.yml`. The Site workflow downloads the asset of the
newest release of each minor line and serves it at `/moon-lander/v/<minor>/`,
with the newest release also at the root and at `/latest/`, and `main` at
`/next/`. Releases `0.1.0` and `0.2.0` have no site asset, so `versions.since`
in `site/site.json` is `0.3`. Until a `0.3` release exists, the root shows `main`
with a pre-release banner.

License: Apache-2.0.
