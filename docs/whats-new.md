---
title: What's new
summary: The main changes of each recent Moon-Lander release, with links to their guides.
order: 1
---
# What's new

This page gives the main changes of each recent release. The
[changelog](https://github.com/moonrockz/moon-lander/blob/main/CHANGELOG.md) has the full list. All Moon-Lander modules share one version
number.

## 0.25.0

**Approve a sign-in on another device.** Use
`moonrockz/moon-lander-core/device` to show a verified link and user code
while your application polls the provider. The grant tracks the next poll,
handles requests to slow down and rejects approvals after expiry or cancellation.

Keep the credential in memory unless the user asks to save it. The optional
`moonrockz/moon-lander-config/credentials` adapter supports Windows Credential
Manager, macOS Keychain and Linux Secret Service.

Install the [two modules](getting-started/install.md#use-device-authorization)
at version `0.25.0`.

## 0.24.0

**Shared diagnostics module, scoped eventing entity manager, and bounded maintenance jobs on four targets.** The new zero-dependency module
`moonrockz/moon-lander-diagnostics` adds checked source spans, lossless source
and document locations, hierarchical diagnostic codes and suppression policies,
multi-file codespan terminal rendering, and canonical JSON/JSONL, LSP 3.17/MEP
and SARIF 2.1.0 codecs.
`moonrockz/moon-lander-eventing/actors` adds the scoped `EntityManager` for
concurrent stream recovery, bounded admission, and idle retirement, and
`moonrockz/moon-lander-eventing/hosting` adds bounded `maintenance_service` and
`archive_service` jobs.

Install them with `moon add moonrockz/moon-lander-diagnostics@0.24.0` and
`moon add moonrockz/moon-lander-eventing@0.24.0`.

## 0.23.0

**Actor coordination and progressive worker pools on four targets.** The new
`moonrockz/moon-lander-actors/coordination` package adds bounded typed
`scatter_gather` and `map_reduce` with `All`, `FirstSuccessful`, `Quorum` and
`BestEffort` completion policies and end-to-end deadlines.
`moonrockz/moon-lander-actors/workers` adds `ServiceDirectory` named routing,
`ProgressiveSession` / `ProgressivePool` for multi-stage replies, opt-in
`RetryPolicy::Idempotent`, and optional `HeartbeatSpec` liveness checks.

Install it with `moon add moonrockz/moon-lander-actors@0.23.0`.

## 0.22.0

**Supervised elastic worker pools and bounded dispatch on four targets.** The
new `moonrockz/moon-lander-actors/workers` package adds local actor routers,
fixed and elastic supervised worker pools (1 to 64 slots), rendezvous hashing
with safe key handoff, `FirstAvailable` readiness-based dispatch, bounded
admission policies (`Reject`, `Suspend`, `WaitUntil`), end-to-end request
deadlines and opt-in coalescing of equivalent waiting reads.

Install it with `moon add moonrockz/moon-lander-actors@0.22.0`. The runtime
also adds `ask_selected` so routed asks watch the selected actor's lifetime
through both admission and reply.

## 0.21.0

**Resource-aware authorization on four targets.** The new
`moonrockz/moon-lander-core/authorization` package lets commands and workers
apply the same policy. A grant can cover a single project or an organization
and its projects. Define which entitlements imply others independently of
that resource hierarchy.

The host supplies sign-in and API access providers. Each decision identifies
the operation, resource and reason. Workers can check current grants after a
queue delay or restart. [Install authorization](getting-started/install.md#use-authorization-on-its-own)
and [choose a guide](guides/authorization/index.md).

## 0.20.0

**Eventing bridges on four targets.** The new optional module
`moonrockz/moon-lander-eventing` connects `moonrockz/eventing@0.1.0` deciders,
projections and reactors to Moon-Lander's mediator, actors and hosting layers across
`wasm`, `wasm-gc`, `js` and `native`.

| Package | Use |
| --- | --- |
| `moonrockz/moon-lander-eventing` | Store-error classification, safe clock, backoff and failure policies, secret-safe logging and observers |
| `moonrockz/moon-lander-eventing/mediator` | `decider_sender`, post-commit `EventPublisher`, `decider_step_sender` and `reactor_topic_handler` |
| `moonrockz/moon-lander-eventing/actors` | Hydrated single-writer `DeciderActor` and supervised timer-driven `ProjectionActor` |
| `moonrockz/moon-lander-eventing/hosting` | `with_eventing`, `projection_service` and `reactor_service` with coalesced wake and graceful drain |

Start with the [eventing guide](guides/eventing/index.md).

**Four-target logging sessions and browser console logging.**
`moonrockz/moon-lander-logging-hosting-async` adds the four-target `session` package
backed by `moonrockz/moon-lander-runtime` and the opt-in `browser` console sink package
for `js` and `wasm-gc`.

## 0.19.0

**One async runtime on four targets.** The new module `moonrockz/moon-lander-runtime`
gives the task, time, cancellation and coordination operations of the framework with one
set of names. On `native`, `js` and `wasm` they are `moonbitlang/core/async`. On `wasm-gc`
a scheduler kernel in MoonBit runs them.

| Driver on wasm-gc | Use |
| --- | --- |
| Virtual time | A sync test. A long wait takes no real time |
| Blocking | A program under Moonrun or a command-line tool |
| Host pump | A browser page or another host that owns the loop |

The async mediator and the actor runtime use the runtime, so topics, time limits and
actors now wait on `wasm-gc`. With no driver, as in `hosting.run_embedded`, a wait is the
typed suspension failure of the embedded host.

Start with the [runtime guide](guides/runtime/index.md).

## 0.18.0

**Service plugins.** The new module `moonrockz/moon-lander-plugins` runs a hosted service
from a plugin. The application uses one contract, so it does not depend on how the plugin
is made.

| Plugin kind | Package | Runs on |
| --- | --- | --- |
| MoonBit code in the program | `moonrockz/moon-lander-plugins` | `native`, `js`, and `wasm` under Moonrun |
| A WebAssembly module, through Extism | `moonrockz/moon-lander-plugins/wasm` | `native` and `js` hosts |
| A native library in Zig, C or another language with a C ABI, linked into the program | `moonrockz/moon-lander-plugins/abi` | `native` |
| A plugin of each kind in its own worker process | `moonrockz/moon-lander-plugins/process` | `native` |

A wasm plugin has no file, network or environment access by default. A worker process
lets the host end a call that does not return, and a crash ends only the worker.

Start with the [plugin guides](guides/plugins/index.md).

## 0.17.0

- The log runtime writes log files on wasm, so a program that `moonrun` or `moonx` runs
  can write to the console and to log files.
- On native and wasm, a log file stays usable after a crash or Ctrl+C: the writer takes a
  lock of the operating system, and the system releases it when the process ends.
- `moonrockz/moon-lander-actors` adds timers, schedules and a test clock, so a test of a
  time limit needs no real wait.

See [the actor runtime guide](../pkgs/actors/runtime/README.mbt.md) and
[Rolling log files](../pkgs/logging/rolling/README.mbt.md).

## 0.16.0

- The `@lander` entry points are complete: `cli`, `Program`, `run_app` and the standard
  flags. See [Moon-Lander](../pkgs/lander/README.mbt.md).
- `moonrockz/moon-lander-hosting` uses the upstream `moonbitlang/core/argparse` again.
- Logging adds category routing, level switches that change at run time, context
  enrichment and configuration binding. See [Logging](../pkgs/logging/README.mbt.md).

## 0.13.0 to 0.15.0

- SignalR hubs that the stock ASP.NET Core SignalR clients can use, in the libraries
  `moonrockz/signalr` and `moonrockz/moon-lander-hubs`, and a host driver for wasm under
  Moonrun (0.13.0).
- One program can serve a web page and its hub from one origin, with no proxy (0.14.0).
- JSON frames have a nesting limit of 64 levels by default (0.15.0).

See the [SignalR guides](guides/signalr/index.md).
