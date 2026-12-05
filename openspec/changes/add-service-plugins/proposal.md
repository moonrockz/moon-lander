# Proposal

## Why

A Moon-Lander host runs only hosted services that are MoonBit code in the same build.
A team that has a service in another language, or wants to isolate a service from the
host, must write its own loader, lifecycle and failure rules.

Example: Acme has a heartbeat service. One version is MoonBit, one is a wasm module
from a partner, and one is a Zig library. Acme wants each of them to start, get
events and stop as a normal hosted service. A crash in the Zig version must not end
the host.

## What Changes

- Add one plugin contract for a service that the host drives through short calls:
  `describe`, `start`, `handle`, `tick` and `stop`. The service asks for its next tick.
  It never owns a loop of the host.
- Add three plugin kinds with the same contract: MoonBit code in the build, a wasm
  module, and native code with a C ABI.
- Define the native ABI in Zig. A generator writes the C header and the MoonBit layout
  constants from the Zig source. A Zig build package gives plugin authors a library with
  the correct options. The first version links a native plugin at build time.
  The contract also permits a later change to load it at run time.
- Add a placement choice that is separate from the kind: in the host process, or in a
  worker process. A worker process lets the host survive a crash and stop a stuck call.
- Add a hosting step that runs a plugin as a hosted service with its own service name.
- Start with a spike that runs one small service as MoonBit, as wasm, as linked Zig and
  in a worker process.

No existing API changes. Programs that use no plugin keep their behavior and
dependencies.

## Capabilities

### New Capabilities

- `service-plugins`: the plugin contract, the call order, ticks, events, call limits,
  failures, and how a plugin runs as a hosted service.
- `wasm-plugins`: wasm modules as plugins: exports, imports, limits, authority and the
  MoonBit guest support.
- `native-plugin-abi`: the Zig contract source, its generated header, layout and
  ownership rules, build-time linking and wake requests.
- `plugin-workers`: plugins in a worker process: start, messages, forced stop, signals
  and cleanup.

### Modified Capabilities

- `framework-modules`: an eleventh framework module, `moonrockz/moon-lander-plugins`,
  with its dependency direction and shared version.
- `framework-publication`: the release publishes fifteen libraries, and a plugin
  consumer is part of the candidate check.

## Tracking

Owner approved on 2026-12-04. Epic `lander-4db`, stories `lander-4db.1` to `lander-4db.6`.
Groups 3 and 4 can run at the same time after group 2.

## Impact

- New module `pkgs/plugins`, with new acceptance programs and fixtures under `tests/`.
- New dependency: `moonrockz/extism`, at an exact version, for the wasm kind only.
- The first Zig source in this repository. Zig is already pinned. An application that
  uses the published module needs only a C compiler.
- New C stubs for the native ABI and for the signals of a worker. `AGENTS.md` permits C
  stubs only as named exceptions. The owner approved these on 2026-12-04.
- New mise tasks, a new CI job on Linux, macOS and Windows, and the module lists in
  `README.md`, `AGENTS.md`, `CONTRIBUTING.md` and the publication scripts.

## Out of scope

- Loading of a native library at run time. A later change adds it to the same contract.
- Worker processes for js hosts and for wasm hosts under Moonrun.
- Ownership of the processes that a worker starts. The upstream request
  `moonbitlang/async#648` is open.
- Automatic restart of a failed plugin.
- A plugin set that comes from configuration, plugin discovery, download and signatures.
- Wasm plugins on wasm and wasm-gc hosts. No engine is available there.
- The WebAssembly Component Model and WASI preview 2.
- A sandbox for native code. A worker process limits crashes and stuck calls. It does
  not limit file or network access.
- A move of the Morphir extension host to this module.
