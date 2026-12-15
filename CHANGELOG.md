# Changelog

## 0.25.0 - 2026-12-15

All eighteen libraries share this minor version. Applications can now guide
users through device authorization and offer to save a credential on a native
host (#206).

### Added

- `moonrockz/moon-lander-core/device` checks the provider's verification
  address against the configured HTTPS address. The prompt contains the
  verified address, user code and expiry. The device code stays with the
  grant and its polling ticket.
- The host supplies HTTP and a monotonic clock. The grant permits one poll
  at a time, handles slow-down replies and discards late or cancelled results
  on native, JavaScript, Wasm and Wasm GC.
- `moonrockz/moon-lander-config/credentials` provides an optional store for
  application credentials in Windows Credential Manager, macOS Keychain or
  Linux Secret Service. Hosts can keep credentials in memory or supply their
  own store when the platform store is unavailable.

## 0.24.0 - 2026-12-14

All eighteen libraries share this minor version. This release publishes the new
zero-dependency module `moonrockz/moon-lander-diagnostics` for the first time
and extends `moonrockz/moon-lander-eventing` with a scoped `EntityManager` and
bounded hosted maintenance and archive jobs on `wasm`, `wasm-gc`, `js` and
`native`.

### Added

- `moonrockz/moon-lander-diagnostics`: the new fourteenth framework module and
  eighteenth published library (`moonbitlang/core` only, zero third-party or
  sibling framework dependencies), organized into five acyclic packages across
  all four targets (#202):
  - `moonrockz/moon-lander-diagnostics/span`: checked source coordinates
    (`SourceId`, `SourceOrigin`, `ByteOffset`, `Utf16Offset`, `Line`, `Column`,
    `ColumnUnit`, `ByteSpan`, `Utf16Span`, `LineColRange`), indexed
    `SourceText`, pure `SourceProvider`, and Unicode display-width calculation.
  - `moonrockz/moon-lander-diagnostics/location`: lossless `Location` covering
    `Source`, `DocumentPath` (with RFC 6901 projection), `Logical`, `Entry`,
    and `Composite`.
  - `moonrockz/moon-lander-diagnostics`: checked hierarchical `Code`,
    five-level `Severity` (`Error`, `Danger`, `Warning`, `Info`, `Hint`) with
    orthogonal `Suppression`, immutable `Diagnostic` with labels, notes, help,
    examples, fix `Suggestion` / `TextEdit` and `data`, `CodeRegistry`, bounded
    completeness-tracking `DiagnosticBag`, and pure `SuppressionPolicy`.
  - `moonrockz/moon-lander-diagnostics/render`: pure short single-line
    renderer, multi-file codespan terminal renderer with Unicode widths and
    per-line ANSI painting, and structured styled-block projection without I/O.
  - `moonrockz/moon-lander-diagnostics/json`: versioned lossless canonical JSON
    and JSONL codecs, bidirectional LSP 3.17 / MEP conversion, and SARIF 2.1.0
    emission.
- `moonrockz/moon-lander-eventing/actors`: scoped `EntityManager` for managing
  event-sourced entities inside one actor scope with shared per-stream
  activations, concurrent recovery across independent streams, manager-local
  ownership, bounded admission (`MaxPendingPerStream`, `MaxConcurrentStarts`),
  `IdlePolicy` retirement (`KeepAlive` or `RetireAfter`), and graceful shutdown
  (#204).
- `moonrockz/moon-lander-eventing/hosting`: bounded `maintenance_service` and
  `archive_service` jobs (`EventingScope::start_maintenance_job`,
  `EventingScope::start_archive_job`) with positive `WorkBudget`, explicit
  source cursors, distinct `MaintenancePassResult` outcomes (`CaughtUp`,
  `Pending`, `Failed`, `RebuildRequired`), coalesced wake without overlapping
  passes, and `ArchivePolicy` verification and removal-boundary hold checks
  (#204).

### Changed

- CI: support the `ci:skip-macos` label on pull requests in
  `.github/workflows/ci.yml` to skip macOS jobs when explicitly requested
  (#204).

### Fixed

- `moonrockz/moon-lander-actors/coordination`: rename the free helper `self`
  parameter in `state.mbt` (#203).

## 0.23.0 - 2026-12-14

All seventeen libraries share this minor version. Install
`moonrockz/moon-lander-actors@0.23.0` to use the new
`moonrockz/moon-lander-actors/coordination` package for typed scatter-gather and
map-reduce across actors and worker pools, plus `ServiceDirectory`,
`ProgressivePool`, opt-in `RetryPolicy::Idempotent` and optional
`HeartbeatSpec` in `moonrockz/moon-lander-actors/workers` on `wasm`, `wasm-gc`,
`js` and `native`.

### Added

- `moonrockz/moon-lander-actors/coordination`: bounded typed `scatter_gather`
  and `map_reduce` over actors and worker pools with `BranchId`, `FanOutLimit`,
  `QuorumCount`, `CompletionPolicy` (`All`, `FirstSuccessful`, `Quorum`,
  `BestEffort`), `GatherState` and end-to-end deadline enforcement across all
  four targets (#200).
- `moonrockz/moon-lander-actors/workers`: typed `ServiceName` and
  `ServiceDirectory` for named service-to-pool routing, `ProgressiveSession`
  and `ProgressivePool` for multi-stage streaming/progressive replies, opt-in
  `RetryPolicy::Idempotent` for bounded retries on transient failures, and
  optional `HeartbeatSpec` for worker liveness checks (#200).

## 0.22.0 - 2026-12-14

All seventeen libraries share this minor version. Install
`moonrockz/moon-lander-actors@0.22.0` and import
`moonrockz/moon-lander-actors/workers` to route typed calls across fixed or
elastic supervised worker pools on `wasm`, `wasm-gc`, `js` and `native`.

### Added

- `moonrockz/moon-lander-actors/workers`: local actor routers, per-slot
  supervised worker pools with interactive and batch priority queues, elastic
  pool supervision with rendezvous hashing and safe key handoff, `FirstAvailable`
  readiness-based dispatch, bounded admission (`Reject`, `Suspend`, `WaitUntil`),
  end-to-end request deadlines and opt-in coalescing of equivalent waiting reads
  (#198).
- `moonrockz/moon-lander-actors/runtime`: `ask_selected` chooses a target actor
  before waiting and watches that actor's lifetime through admission and reply
  (#198).
- Authorization documentation guides that walk from a first access check to
  delegated background work (#197).

### Changed

- Update `zig-cross` to 0.5.1 and pin MoonBit to `1.0.0-rc2` (#196).

## 0.21.0 - 2026-12-12

All seventeen libraries share this minor version. Install
`moonrockz/moon-lander-core@0.21.0` and import
`moonrockz/moon-lander-core/authorization` to check access on `wasm`,
`wasm-gc`, `js` and `native`.

### Added

- The new authorization package separates OpenID Connect sign-in from OAuth 2.0
  API access. Applications supply the providers. The core module adds no OAuth
  or JWT dependency (#194).
- Policies support direct grants, role and group mappings, required scopes,
  entitlement implications and resource inheritance. A single grant must
  cover both the operation and the resource (#194).
- Commands and background workers can check the current policy before each
  effect. Decisions distinguish the actor from the grantor and give a reason
  and audit evidence without credentials (#194).

### Changed

- Update `moonbitstack/mooncrypt` to 0.5.3 for Sigstore (#185),
  `moonbitlang/x` to 0.5.10 for configuration and
  `moonbit-community/unicode-data` to 0.9.0 for hosting (#194).

### Fixed

- The runtime conformance tests allow for timer jitter on real hosts and keep
  the exact deadline on a virtual clock (#193).

## 0.20.0 - 2026-12-07

All seventeen libraries share this minor version. This release publishes the new optional
module `moonrockz/moon-lander-eventing` for the first time, bridging
`moonrockz/eventing@0.1.0` deciders, projections and reactors into Moon-Lander's mediator,
actors and hosting layers on all four targets (`wasm`, `wasm-gc`, `js` and `native`). It
also adds a four-target bounded async logging session and opt-in browser console logging
on `js` and `wasm-gc`. The API changes only add to 0.19.0.

### Added

- `moonrockz/moon-lander-eventing`: the optional thirteenth framework module and
  seventeenth published library, pinned to `moonrockz/eventing@0.1.0`. The root package
  provides typed store-error classification (`EventStoreErrorKind`, `FailureDisposition`),
  safe epoch-millisecond clock adaptation (`clock_from_epoch_millis`), immutable
  `AttemptCount`, `BackoffPolicy`, `FailureLimit` / `FailurePolicy`, `EventCount`,
  `PublishFailurePosition`, secret-safe logging enrichment and composable
  `EventingObserver` hooks on all four targets (#188).
- `moonrockz/moon-lander-eventing/mediator`: `StreamCommand`, async `decider_sender`,
  post-commit `EventPublisher` (per-event and batch, sequential and concurrent, with
  `PublishFailurePolicy`), pure sync `decider_step_sender` and `publish_events_sync`,
  `reject_on_domain_rejection` middleware and `reactor_topic_handler` with
  `CorrelationId` and `CausationId` propagation (#189).
- `moonrockz/moon-lander-eventing/actors`: hydrated single-writer `DeciderActor` with
  optimistic concurrency re-hydration and pure `decider_receive`, supervised timer-driven
  `ProjectionActor` with wake, backoff, failure and codec policies, and
  `reactor_projection_handler` (#190).
- `moonrockz/moon-lander-eventing/hosting`: `EventingScope` (`with_eventing`) on
  `moonrockz/moon-lander-runtime`, `runtime_clock`, `projection_service` and
  `reactor_service` with coalesced wake and graceful batch drain, plus the
  [eventing guide](docs/guides/eventing/index.md) and four-target acceptance suite (#191).
- `moonrockz/moon-lander-logging-hosting-async/session`: four-target bounded async
  logging session backed by `moonrockz/moon-lander-runtime`, re-exported by
  `moonrockz/moon-lander-logging-hosting-async/runtime` (#186).
- `moonrockz/moon-lander-logging-hosting-async/browser`: opt-in `js` and `wasm-gc`
  browser console logging with TypeScript host adapters, `CustomSinkName`, and
  `SinkTarget::Custom` (#186).

### Fixed

- `moonrockz/moon-lander-runtime`: allow 1 ms of rounding when checking a sleep on a real
  host clock (#183).

## 0.19.0 - 2026-12-06

All sixteen libraries share this minor version. This release publishes the new module
`moonrockz/moon-lander-runtime` for the first time. It gives one async contract on four
targets: `moonbitlang/core/async` stays the engine on native, js and wasm, and a new
scheduler kernel in MoonBit is the engine on wasm-gc. The async mediator and the actor
runtime use it, so both now wait and run concurrent work on wasm-gc. The API changes only
add to 0.18.0.

### Added

- `moonrockz/moon-lander-runtime`: the async contract of the framework. It has task groups
  and tasks, `pause`, `sleep`, `now`, time limits, cancellation, `Mutex`, `Cond`,
  `Semaphore` and `Queue`. On native, js and wasm these are the types and functions of
  `moonbitlang/core/async` (#181).
- `moonrockz/moon-lander-runtime/kernel`: a scheduler with a ready queue, timers and
  wake-ups. The driver gives the time, and a step has a checked budget. It runs on all four
  targets without an event loop (#181).
- `moonrockz/moon-lander-runtime/driver`: three drivers for wasm-gc. A virtual-time driver
  for tests, a blocking driver for a program, and a host pump for a host that owns the
  loop, such as a browser page (#181).
- `moonrockz/moon-lander-mediator/async`: `timeout`, `topic`, `Topic::publish` and
  `Topic::publish_concurrent` build on wasm-gc. Under a driver, handlers overlap and the
  timeout middleware ends a slow step (#181).
- `moonrockz/moon-lander-actors/runtime`: builds and tests on wasm-gc under a driver of the
  runtime module (#181).

### Changed

- `moonrockz/moon-lander-mediator` and `moonrockz/moon-lander-actors` import
  `moonrockz/moon-lander-runtime`. On native, js and wasm their public types do not
  change (#181).
- On wasm-gc with no driver, as in `hosting.run_embedded`, work that does not wait ends,
  and a wait is the typed suspension failure of the embedded host. The program no longer
  stops (#181).

## 0.18.0 - 2026-12-05

All fifteen libraries share this minor version. This release publishes the new optional
module `moonrockz/moon-lander-plugins` for the first time. With it, an application runs a
hosted service from MoonBit code, a WebAssembly module or a linked native library, under
one contract, and a native host can run a plugin of each kind in a worker process.
Its new dependency is `moonrockz/extism@0.3.1`. The API changes only add to 0.17.0.

### Added

- `moonrockz/moon-lander-plugins`: one contract for each plugin kind. It has the message
  encoding, a pure session with the call order and the failure rules, `Service` for a plugin
  in MoonBit code, and the `Plugin` and `Transport` traits, on all four targets (#173).
- `moonrockz/moon-lander-plugins/hosting`: `with_plugins` and `plugin_service` run a plugin
  as a hosted service, with a call limit and the plugin log under the service name (#173).
- `moonrockz/moon-lander-plugins/wasm`: `WasmPlugin` runs a WebAssembly module through
  Extism on native and js. It has memory, time and output limits, and no authority by
  default (#175).
- `moonrockz/moon-lander-plugins/guest`: `Guest` exports a MoonBit `Service` as a wasm
  plugin (#175).
- `moonrockz/moon-lander-plugins/abi`: `NativePlugin` runs a plugin in Zig, C or another
  language with a C ABI, linked into a native program. The package ships a generated C
  header, a Zig build package with `addPlugin`, and wake requests from plugin threads
  (#176). A consumer with a plugin in C needs no Zig.
- `moonrockz/moon-lander-plugins/process` and `moonrockz/moon-lander-plugins/worker`:
  `WorkerPlugin` runs a plugin of any kind in its own process, with an enforced call limit,
  only the environment that the application gives, and standard error in the log.
  `serve` is the serve loop of a worker program, and it ignores the console interrupt and
  the termination signal (#177).

## 0.17.0 - 2026-12-04

All fourteen libraries share this minor version. The log runtime now writes log files
on wasm, and a log file stays usable after its process stops without a cleanup.
`moonrockz/moon-lander-actors` adds timers, schedules and a test clock. The API changes
only add to 0.16.0.

### Added

- `moonrockz/moon-lander-logging-hosting-async`: the `runtime` package also builds for
  wasm, so a program that `moonrun` or `moonx` runs can write to the console and to log
  files. It now supports `native+wasm+js` (#169).
- `moonrockz/moon-lander-actors`: `Schedule` with `fixed_delay`, `exponential`, `up_to`
  and `delays` on all four targets (#170).
- `moonrockz/moon-lander-actors/runtime`: `Scope::send_after` and
  `Scope::send_repeated` with `Timer::cancel` and `CancelOutcome`, and keyed timers that
  an actor owns (`ActorContext::timers`, `Timers::start_single`,
  `Timers::start_repeated`, `Timers::cancel`) (#170).
- `moonrockz/moon-lander-actors/runtime`: `TestClock`, the `clock` argument of `scope`,
  and `run_script` with `ScriptStep`, so a test of time limits needs no real wait (#170).

### Changed

- `moonrockz/moon-lander-logging-hosting-async`: on native and wasm, a writer of a log
  file takes an exclusive lock of the operating system on `<name>.log.lock`. The system
  releases it when the process ends, so a crash or Ctrl+C no longer stops later
  sessions from writing. The empty lock file stays. Node.js has no such lock and keeps
  the marker file (#169).

### Fixed

- `moonrockz/moon-lander-actors/runtime`: a producer that is cancelled while it waits
  for mailbox space no longer admits its message (#170).

## 0.16.0 - 2026-12-03

All fourteen libraries share this minor version. This release completes the
`add-host-lifecycle` batteries-included `@lander` entry points, returns
`moonrockz/moon-lander-hosting` to upstream `moonbitlang/core/argparse`, and
adds category routing, dynamic level switches, explicit context enrichment, and
declarative logging configuration binding. The API changes only add to 0.15.0.

### Added

- `moonrockz/moon-lander`: batteries-included `@lander` host pipeline (`cli`,
  `formats`, `conventions`, `no_standard_flags`, `no_environments`, `command`,
  `build`, and target-dispatched `run` / `run_app`), compiled README examples,
  a single-source 4-target driver fixture, and acceptance suites covering
  defaults, formats, partial settings, and native `SIGINT` (#167).
- `moonrockz/moon-lander-hosting`: `Program` trait, `StandardFlag` and
  `StandardFlags` (`command_with_standard`, `enable_standard_flags`,
  `disable_standard_flags`), `enable_environments` / `disable_environments`,
  `default_formats` / `select_formats` (with snapshotted format extensions),
  `with_factory` / `build_ready`, `HostError::{UnknownFormat, MissingServicesFactory}`,
  `run_app` / `run_embedded_app`, and the Morphir-shape bare `@hosting`
  integration acceptance suite (#167).
- `moonrockz/moon-lander-logging`: category routing and dynamic level switches
  (`Logger::enabled_for`, `LevelFilter`, `CategoryPrefix`, `FilterError`,
  `FilterRules`, `LevelSwitch`, `FilterSwitch`) and explicit context enrichment
  (`context()`, `all_properties()`, `with_property`, `with_properties`,
  `scoped`) with JSONL v1/v2 emission and opt-in `include_context` on text
  formatters (#166).
- `moonrockz/moon-lander-logging-hosting-async`: session-level and per-sink
  `FilterRules` / `FilterSwitch` support and opt-in `include_context` on
  `ConsoleSink` and `FileSink` (#166).
- `moonrockz/moon-lander-hosting/logging/config` and `moonrockz/moon-lander-hosting/logging`:
  portable declarative logging configuration binding (`[logging]`,
  `[logging.categories]`, `[logging.console]`, `[logging.files.<name>]`,
  `[logging.queue]`), post-config `run_with_setup`, and config-driven
  `run_configured` / `run_configured_with_session` entry points (#166).

### Changed

- `moonrockz/moon-lander-hosting`: switch back from vendored argparse to
  upstream `moonbitlang/core/argparse` via `Command::parse_outcome` and remove
  `pkgs/hosting/vendor/` (#167).

## 0.15.0 - 2026-12-03

All fourteen libraries share this minor version. `moonrockz/signalr` now limits JSON
nesting depth to 64 levels by default and converts `HubValue` to and from JSON
iteratively, so a deeply nested frame cannot overflow the call stack. The API changes
only add to 0.14.0.

### Added

- `moonrockz/signalr`: `DepthLimit` (`DepthLimit::levels`, `DepthLimit::to_levels` and
  `DepthLimit::default_message_depth()`, default 64 levels matching ASP.NET Core
  SignalR and `System.Text.Json`), `LimitError::NotPositiveDepth`, and
  `ProtocolError::MessageTooDeep` (#164).
- `moonrockz/signalr`: `max_depth~` on `HubMessage::parse`, `HandshakeRequest::parse`,
  `HandshakeResponse::parse`, `NegotiateResponse::parse`, `HubValue::parse_json` and
  `HubValue::from_json`, and `max_message_depth~` on `ProtocolState::server` and
  `ProtocolState::client` (#164).
- `moonrockz/signalr/server`: `max_message_depth~` on `ServerOptions::new`, default 64
  levels (#164).
- `moonrockz/signalr/client`: `max_message_depth~` (default 64 levels) and optional
  `max_message_size?` (default none) on `ClientOptions::new` (#164).

### Fixed

- `moonrockz/signalr`: enforce JSON nesting depth in an iterative pre-parse scanner
  before `@json.parse` runs and rewrite `HubValue::from_json` and `HubValue::to_json`
  iteratively so deeply nested JSON cannot overflow the call stack on `wasm`,
  `wasm-gc`, `js` or `native` (#164).

## 0.14.0 - 2026-12-03

All fourteen libraries share this minor version. One program can now serve a web page
and its SignalR hub from one origin, with no proxy in front. The API changes only add
to 0.13.0.

### Added

- `moonrockz/signalr/server`: two options of `ServerOptions` (#162). A hub of
  `moonrockz/moon-lander-hubs` gets them through `hub_service`.
  - `fallback` answers each request for a path that is not of the hub, for example
    with a web page. Before, such a request always got the status 404.
  - `admit` sees each request first, for the hub and for other paths. A denial gives
    the status 403, also for a WebSocket, which has no CORS check.
- The types `HttpRequest`, `HttpReply`, `HttpReplyError` and `Admission` for the two
  options. A test makes them with no socket (#162).
- The guide [Connect a client](https://moonrockz.github.io/moon-lander/docs/guides/signalr/clients/)
  shows a page and its hub on one server (#162).

### Changed

- `moonrockz/signalr/server`: a client that does not send its request body, or does
  not take the next 64 KiB of a reply, loses its connection after
  `handshake_timeout`. Before, it could hold a place of `max_connections` with no end
  (#162).
- `moonrockz/signalr/server`: the reason of a `Refused` event hides the bearer token
  and the query values `access_token` and `id`. Before, it hid only the token that the
  server used (#162).

### Known limits

- The fallback gets no request body, gives no stream, and sets at most one cookie in a
  reply.

## 0.13.0 - 2026-12-02

All fourteen libraries share this minor version. Moon-Lander gets SignalR hubs
that the stock ASP.NET Core SignalR clients can use, in two new libraries, and a
host driver for wasm under Moonrun. One change in hosting is breaking; see
"Changed (breaking)".

### Added

- `moonrockz/signalr`, a new standalone library for the ASP.NET Core SignalR hub
  protocol with JSON. It imports only the MoonBit core library (#159).
  - The root package has the protocol types, typed methods and contracts, and
    `Codec[T]` with the System.Text.Json defaults of SignalR. It runs on all four
    targets.
  - `moonrockz/signalr/server` is a hub server for native and for wasm under
    Moonrun, with the WebSocket transport, sign-in, time and size limits, and a
    graceful drain.
  - `moonrockz/signalr/client` is a typed client for native and js (browsers,
    Node.js and Bun), with streams in both directions.
- `moonrockz/moon-lander-hubs`, a new optional library for typed hubs: handlers,
  connections, groups and users, method policies, a recorder for tests with no
  network, and `hub_service`, which runs a hub server in a host (#159).
- `moonrockz/moon-lander-hosting/moonrun`: a host driver for wasm under Moonrun
  and `moonx`. Hooks and the command can wait, the shutdown timeout applies, and
  SIGINT and SIGTERM stop the host gracefully. `@hosting.run` is now available on
  wasm, where it reads configuration from the injected file tree (#159).
- The [SignalR guides](https://moonrockz.github.io/moon-lander/docs/guides/signalr/):
  a first chat, clients, rooms and users, streams, payloads, sign-in, tests,
  production, troubleshooting, and a page for ASP.NET Core users (#160).

The test suite runs the server and the client against ASP.NET Core on .NET 10 and
11 and against `@microsoft/signalr` 10.x and 11.x.

### Changed (breaking)

- `moonrockz/moon-lander-hosting`: `SignalKind` has the new case `Unidentified`,
  with the exit code 1. Code that matches every case of `SignalKind` must add it.
  Only the Moonrun driver gives this case.

### Known limits

- SignalR: there is no MessagePack, Server-Sent Events, long polling, stateful
  reconnect or backplane. One server knows only its own connections.
- SignalR: the server has no TLS and no CORS. Put it behind a proxy; see the
  production guide.
- The Moonrun driver cannot name the signal that stops the host, and a second
  signal does not stop the process at once. These limits stay until core async
  has a public signal observer (moonbitlang/core#5041).

## 0.12.0 - 2026-12-01

All twelve libraries share this minor version. The libraries move to MoonBit
1.0.0-rc1 and to `moonbitlang/core/async`, the async runtime of the MoonBit core
library. This release is breaking for every consumer: it needs MoonBit 1.0.0-rc1
or later; see "Changed (breaking)".

### Changed (breaking)

- The libraries need MoonBit `1.0.0-rc1+3c0520448` or later. They use core APIs
  that exist only in MoonBit 1.0 (`Set::insert`, `SortedMap::empty`,
  `@string.parse_bigint`). The toolchain moves from 0.10.17 through 0.10.18
  (#154) and 0.10.20 (#155) to 1.0.0-rc1 (#156).
- config, mediator, logging-hosting-async, actors, hosting and the umbrella use
  `moonbitlang/core/async`. No library imports the standalone `moonbitlang/async`
  module now. On native, an application that also links standalone
  `moonbitlang/async` 0.22.5 or older does not link (`duplicate symbol
  definition: _pool`), because that version has its own thread pool. Use
  `moonbitlang/core/async` in the application too.
- `moonrockz/moon-lander-actors/runtime`: `Subject::from_queue` takes a
  `moonbitlang/core/async/aqueue` queue.
- `moonrockz/moon-lander-moonx` qualifies only the stock toolchain of the primary
  pin, now `1.0.0-rc1+3c0520448`. Stock 0.10.16 and 0.10.17 are no longer
  qualified; `moonrockz/moon-lander-moonx@0.11.0` stays available for them.

### Changed

- Dependencies: `moonrockz/ion` 0.8.0, which uses `moonbitlang/core/async`, so a
  consumer resolves no standalone async module; `moonbitlang/x` 0.5.9;
  `moonbit-community/toml` 0.5.2, `yaml` 0.0.10 and `unicode-data` 0.8.1;
  `moonbitstack/mooncrypt` 0.5.2 in `moonrockz/sigstore`.
- A YAML `!!int` whose text is not an integer raises a configuration parse
  error. Before, the program aborted.
- The hosting shutdown and the actor cleanup report `ShutdownTimedOut` and
  `CleanupTimedOut` also when a hook catches the cancellation of the time limit
  and returns. Core async gives the hook's result in that case, where the
  standalone module gave none.

## 0.11.0 - 2026-10-31

All twelve libraries share this minor version. The actors module gets runtime
events, and the Sigstore verifier checks RFC 3161 timestamps. The actors
changes are compatible: the new arguments are optional. The Sigstore changes
break callers of `VerifiedBundle` fields and callers that match every case of
`Failure` or `Feature`; see "Changed (breaking)".

### Added

- `moonrockz/moon-lander-actors`: an opt-in runtime event channel, the useful
  part of the Akka and Pekko `EventStream` without a global bus.
  `RuntimeEvents` goes to `scope(events~)`, and child scopes of actors use the
  same channel. Subscribers get the read-only `ActorEvent` values `Started`,
  `Ended` (with the `ActorEnd` of `status()`) and `Undelivered` (`Full`,
  `Closed` or `Discarded`). Application code cannot publish an event.
- Delivery never waits for a subscriber and never fails because of one. A full
  subscriber drops the event and `EventSubscription::dropped_count` counts it.
  The runtime publishes no event about the delivery of an event. A scope
  without a channel does no event work.
- `PayloadPolicy[M]` in the portable root selects the payload of an
  `Undelivered` event as an Ion value: `omit` (the default, because messages
  can hold secrets), `ion` for a protocol with `ToIon`, `json` as a bridge for
  a protocol with core `ToJson`, and `encode` for a custom or redacted form.
  `start`, `start_with`, `spawn` and `respond` take an optional `payload`. The
  runtime encodes only when the channel has a subscriber and gives each
  subscriber its own copy.
- The actors module imports `moonrockz/ion@0.6.0`, only its
  `moonrockz/ion/ion` data-model package. `mise run validate` rejects any other
  Ion package in actors.
- `moonrockz/sigstore` verifies RFC 3161 timestamps (TimeStampResp, CMS SignedData
  and its signed attributes, the TSA chain at the timestamp time, the imprint over
  the bundle signature). Bundles with no transparency log entry verify when a
  timestamp gives their time, as for attestations of private repositories and the
  release attestations of GitHub immutable releases.
- `TrustedRoot::github()` pins the trusted root of GitHub's Sigstore instance (TUF
  target SHA-256 `484cdfe1…fbb7`). `TrustedRoot::combine` and
  `TrustedRoot::github_attestations()` join roots; an SCT is required only for
  authorities whose root lists CT logs.
- `Policy::github_release(repository, tag~)` with `ReleaseTag`,
  `PredicateType::github_release_v0_2()` and `PolicyMismatch::ReleaseMismatch` match
  the release predicate (repository, tag, purl, optional repository and owner IDs).
- Rekor v1 `intoto/0.0.2` entries verify.
- An empty SCT list, and PrintableString or IA5String text outside its character
  set, are refused.

### Changed (breaking)

- `VerifiedBundle` replaces `log_id`, `log_index` and `integrated_time` with
  `times : Array[VerifiedTime]`, each with a `TimeSource` (`Log` or `Authority`).
- `Failure` gains `Timestamp`, `TimestampAuthority` and `TimestampTime`;
  `Feature::TimestampAuthority` becomes `Feature::TimestampAlgorithm`; `Statement`
  gains `predicate`. A caller that matches every case adds the new arms.
- Every log entry and every timestamp of a bundle must verify. A leaf whose
  certificate authority comes from a root that lists transparency logs (such as
  public good) still needs a log entry from one of them; a timestamp alone is not
  enough. An SCT must come from a CT log of the same root as its authority.

## 0.10.0 - 2026-10-31

All twelve libraries share this minor version. The Sigstore verifier module is
published for the first time. Existing public APIs remain compatible.

### Added

- `moonrockz/sigstore`: pure, portable verification of Sigstore bundles and
  GitHub artifact attestations on wasm, wasm-gc, JavaScript and native. It
  checks the DSSE or message signature, the Fulcio certificate chain and SCT,
  and the Rekor v1 entry with its inclusion proof and checkpoint, against a
  trusted root, a publisher identity policy and a given time. A verdict gives
  one typed reason, and unsupported bundles (Rekor v2, timestamp authorities,
  public keys) give a typed not-supported reason. The module embeds the pinned
  Sigstore public-good root and imports `moonbitstack/mooncrypt@0.4.4`.
- Publish and verify `moonrockz/sigstore` as the twelfth library, after
  `moonrockz/openrpc`, with an isolated registry consumer that verifies a real
  GitHub bundle on all four targets. `mise run check:sigstore` fails when a
  target runs zero sigstore tests, `mise run check:sigstore-assets` rejects a
  stale generated root or fixture, and the manual `mise run bench:sigstore`
  times one verification.
- `Policy::github_workflow` requires SLSA provenance v1 by default, as
  `gh attestation verify` does; give `predicate_type=` for another type.

### Not supported yet

- RFC 3161 timestamps (the only time source of attestations from private
  repositories and GitHub immutable releases), Rekor v2 entries, managed-key
  bundles and Ed25519 or RSA keys give `Rejected(Unsupported(...))`. A Sigstore
  TUF client that refreshes the trusted root is a later change.

## 0.9.0 - 2026-10-30

All eleven libraries share this minor version. The optional Moonx launcher
module is published for the first time. Existing public APIs remain compatible.

### Added

- `moonrockz/moon-lander-moonx`: immutable typed process, argument, shutdown,
  private Node payload and completion values. The policy root supports wasm,
  wasm-gc, JavaScript and native; the synchronous process driver supports wasm
  and native with a separate parent runtime.
- Original POSIX SIGINT/SIGTERM forwarding with genuine Node-owned host
  completion, bounded child reaping, idle stdin and protected finalization.
  Materialize complete Node/worker layouts in a private owned directory and
  remove them after reaping, including startup failure and cancellation.
- Public `/launch` with opaque argv and binary streams. Parent `--json` owns
  help, usage errors and not-started reports. A started child owns its output
  and application result schema. Node is an explicit prerequisite.
- Licensed frozen async0.22.5 source with deterministic provenance, drift
  checks, retained upstream tests and documented maintenance/removal criteria.
- Eleven-library publication and source-archive verification, with separate
  cold default-registry source and public Moonx asset qualification on stock
  0.10.16+b1a0e846e and 0.10.17+d971670cd.

### Platform behavior

- Stock Windows Moonrun delivers parent Ctrl-C to Node as Ctrl-Break. A genuine
  Moon-Lander Node host reports Quit/131 while the parent retains Interrupt and
  its full Windows cancellation status. This documented limitation does not
  change existing native, JS, embedded or actor behavior. Actual Windows finite
  transport, Ctrl-Break, forced reaping and private payload cleanup are qualified.

## 0.8.0 - 2026-10-29

All ten libraries share this minor version. The optional actors module is
published for the first time. Existing public APIs remain compatible.

### Added

- `moonrockz/moon-lander-actors`: local typed actors with private state,
  scope-owned lifetimes and bounded FIFO mailboxes. Add blocking admission,
  nonblocking `try_send`, backpressure and cancellation-safe admission.
- Composable `Receive` values, selective receive, state actors, deterministic
  message-based test runners and stack-safe receive loops. The policy root
  supports wasm, wasm-gc, JavaScript and native; the actor runtime supports wasm,
  JavaScript and native.
- Typed request/reply with admission-and-reply deadlines, subjects, services and
  responders. Add close, drain, cancellation, protected cleanup, initialization,
  child scopes, scoped names and addresses, immutable directories and event
  topics. The actors module imports only core and `moonbitlang/async` and remains
  separate from the umbrella module.
- Notebook virtual text file trees with checked relative paths, explicit empty
  directories and typed conflict errors. DIB file declarations and Jupyter
  `metadata.vfs` read and write the same portable model through `TreeFormat`.
- Whole source-notebook conversion between DIB and Jupyter, with preserved cell
  order, empty cells, source boundaries and custom kernel identities. The default
  policy rejects reported losses; explicit `SourceOnly` returns typed loss
  reports with the converted notebook and serialized text.
- Configured DIB `Codec` and the open `KernelDescriptor` trait for shared kernel
  registration and source-mode settings.

### Changed

- Replace the private docs generator with published Telescope 0.5.1, retaining
  docs/API routes, anchors, diagrams, search and versioned release assets.
- Add the Moonrockz bunny-and-lander mascot, logos and browser icons, a new
  landing page, and Smithy light/dark colors. Native Windows docs tooling uses
  the upstream host-path repair and a tested local API-index link adapter.
- Publish and verify the actors library alongside the existing nine libraries,
  with isolated candidate/public consumers and supported-target checks.

### Fixed

- Read nested Polyglot and legacy kernelInfo registrations so custom notebook
  kernels remain self-describing after source conversion.

## 0.7.3 - 2026-10-28

All nine libraries share this patch version.

### Fixed

- Add optional `completed(outcome, selected)` reporting to console and both
  logging bridge entry points. Applications can report clean pending stops before
  any hook or command, after diagnostic finalization, without a copied driver.
- Protect once-only reporting from cancellation and preserve selected signal
  precedence when reporting raises. Default callers and embedded execution keep
  their behavior. Qualify real native/Node/Bun lifecycle output and fresh public
  completion consumers for selected 130/143.

## 0.7.2 - 2026-10-28

All nine libraries share this patch version.

### Fixed

- Add `Context.stop_requested()`, `Lifetime.stop_requested()` and
  `StopToken.stop_requested()` for synchronous foreign callbacks on the host
  thread. They poll the existing registered probes and retained stop request
  without querying the current coroutine. Task-aware cancellation, first stop
  reason and signal exit-code precedence remain compatible.
- `mediator/async` sender and before/after/finally middleware composition can
  be imported on all four targets. Non-suspending async sends work under the
  embedded host on wasm and wasm-gc, with no event loop. Timeout and topic
  operations retain their existing wasm/JS/native behavior and target boundary.
- Qualify real native/JS asynchronous completion, including a JavaScript
  Promise, typed failure, cancellation, finalization and timeout compatibility.
  Fresh registry consumers execute the same public composition through the
  embedded or runtime host path on each target.
- Worker acceptance timeouts now report their typed child phase and streamed
  output. Existing deadlines, true signal reasons/codes and drain assertions
  stay in place; this adds evidence for the intermittent worker follow-up.

## 0.7.1 - 2026-10-28

All nine libraries share this patch version. Existing logging bridge callers
and default signal handling remain compatible.

### Fixed

- The public hosting logging bridge now forwards an optional enclosing
  `SignalProbe` to the console driver, retaining the actual signal reason and
  exit code through cleanup, including non-yielding JavaScript workers.
- Add `logging.run_with_session` so a real diagnostic hosted service can close
  and drain its session before telemetry stops. Unconditional final cleanup,
  repeated close, cancellation protection and direct failure reporting remain
  safe after early hosted close. Only records accepted before close are covered
  by its drain; later log attempts cannot reopen the session.
- Qualify ordered drain, startup failure, skipped/timed-out stop hooks,
  cancellation, sink failures and public bridge consumers on native and
  JavaScript, with parent-owned worker SIGINT/SIGTERM coverage.

## 0.7.0 - 2026-10-28

All nine libraries share this version. Existing discovery, DIB encoding and
array-form JSON logging defaults remain compatible.

### Breaking changes

- Exhaustive `ConfigError` matches must handle `ConventionPolicy`. Its typed
  `ConventionRule` identifies invalid discovery-policy inputs.

### Added

- Opt-in workspace-first discovery with public root evidence, ordered format
  groups, supplemental workspace documents and selected-file overlays. JSON5/JSON,
  YAML/YML and TOML can compose at each source stage. Normalized file identities
  prevent duplicate selected-file loads, transforms and reports.
- Layered configuration profiles retain each control and group definition's
  original source. Selecting a discovered base preserves control authority;
  external selected files remain unable to activate profiles.
- Enclosing-host shutdown through `Lifetime::stop_from_embedder` and
  `RunOutcome::stop_reason`. An optional `SignalProbe` lets a native or JavaScript
  console run observe signals owned by an enclosing process without installing
  console listeners, including a spinning worker and protected cleanup.
- Lossless DIB source mode preserves empty and consecutive cells and their source
  boundaries. Existing normalized encoding remains the default.
- `format_json_object_line` and the rolling sink's `NamedObject` policy emit named
  values under `properties`. The last occurrence wins; repeated names also have
  all values, including the winner, in ordered `duplicateProperties` arrays.
  Nulls, arrays and objects retain their JSON types. The duplicate object is
  omitted when no names repeat; the existing array formatter and sink default
  retain schema 1.
- Public rolling-sink, embedding, disk-adapter and isolated registry-consumer
  regressions for these APIs, with portable configuration and DIB coverage on
  wasm, wasm-gc, JavaScript and native.

### Fixed

- Preserve the enclosing-workspace search's skip-ambiguous fallback when ordered
  formats use `NearestFile`. Workspace-first discovery still rejects an examined
  ambiguous location.

## 0.6.0 - 2026-10-28

The framework libraries are now published to mooncakes.io. Earlier releases
omitted them from the publication list. All nine libraries use version `0.6.0`
and exact sibling dependency versions. The release also adds opt-in configuration
profiles.

### Breaking changes

- Configuration providers use `Expansion::new` and accessors in place of record
  literals and field reads. Complete `DiscoveryOptions` literals add
  `profiles: Unspecified`. Exhaustive matches must handle
  `ProfileFile(ProfileName)` and `ConfigError::Profile`.

### Changed

- Update the direct `moonbitlang/x` dependency to `0.5.6` in configuration, the
  docs tool and task scripts. Other direct library pins already match the latest
  stable registry versions.

### Added

- Opt-in configuration profiles with ordered activation, defaults, includes,
  bounded groups and adjacent profile files. Activate them through typed
  options, `--profiles`, prefixed variables or eligible base files. Loaded
  configuration and host contexts expose immutable profile resolution.
- Public modules: `moonrockz/moon-lander-core`, `moonrockz/moon-lander-logging`,
  `moonrockz/moon-lander-config`, `moonrockz/moon-lander-mediator`,
  `moonrockz/moon-lander-logging-hosting-async`, `moonrockz/moon-lander-hosting`
  and `moonrockz/moon-lander`. `moonrockz/notebooks` and `moonrockz/openrpc`
  are republished at the same version.
- Dependency-ordered publication, archive audits and isolated registry consumer
  checks for every library. Public archive checksums and format override checks
  must pass before GitHub release creation.
- Private manifests for tooling, tests and generated consumers, with an enforced
  nine-library publication allowlist.

## 0.5.0 - 2026-10-28

Moon-Lander adds console and rolling file logging. The shared workspace version
moves to `0.5.0`, so `moonrockz/notebooks` and `moonrockz/openrpc` are
republished unchanged at `0.5.0`. The framework modules, including the new
`moonrockz/moon-lander-logging-hosting-async`, are not published.

### Added

- `moonrockz/moon-lander-logging`: `LogEvent::segments` gives the message as
  ordered literal and bound-value segments. The new pure packages work on all four
  targets: `formatting` (UTC `LogTimestamp`, `LogRecord`, the Literate and plain
  console layout, the text file layout and JSON Lines version 1 with ordered
  `{name, value}` properties) and `rolling` (`LogFileStem`, `FileSet`,
  `RollingPolicy`, `Retention`, `ByteCount` and the rolling plan and retention).
- `moonrockz/moon-lander-logging-hosting-async`, a new optional module that
  imports core, logging and `moonbitlang/async` only. Its root has typed
  settings (`SessionSettings`, `ConsoleSink`, `FileSink`, queue and record limits,
  `ColorMode`) and reports. Its `runtime` package (native, and js on Node.js and
  Bun) has `with_session`: a bounded queue that drops the newest record when it
  is full and counts each drop, one writer task, `drain` and `close`, the console
  on standard error by default, and daily plus 10 MiB rolling text and JSON Lines
  files that keep the newest 31, guarded by an ownership marker.
- `moonrockz/moon-lander-hosting`: `@console.run` takes an optional `finalize`
  step that runs after the run and its reports, before the process ends;
  `report_writer` sends the default report lines to a writer; and the new
  `hosting/logging` bridge runs a host with a logging session and drains it
  before exit, also after a start failure, a shutdown timeout or a first signal.

## 0.4.0 - 2026-10-27

Moon-Lander splits the framework into six modules, adds the application host
and the logging module, and types the configuration file-tree paths. The shared
workspace version moves to `0.4.0`, so `moonrockz/notebooks` and
`moonrockz/openrpc` are republished unchanged at `0.4.0`. The framework modules
are not published.

### Breaking changes

- The framework is six modules. `moonrockz/moon-lander/config` is now
  `moonrockz/moon-lander-config` (`@config`), with `conventions`, `host` and
  `browser` below it; `moonrockz/moon-lander/config/formats/<name>` is
  `moonrockz/moon-lander-config/parsers/<name>`, and the linked format set is
  `moonrockz/moon-lander-config/formats`. The mediator is
  `moonrockz/moon-lander-mediator` (`@mediator`), with the async mediator in
  `moonrockz/moon-lander-mediator/async`. The host is
  `moonrockz/moon-lander-hosting`. `moonrockz/moon-lander` stays the umbrella
  module.
- `moonrockz/moon-lander-mediator`: a caller cannot make an invalid
  `MediatorError`. Use `MediatorError::rejected(reason)` in place of the
  `Rejected` constructor, give `timed_out` and the async `timeout` middleware a
  core `TimeLimit`, and read publish failures through the collection accessors.
- `moonrockz/moon-lander-config`: every `FileTree` path parameter, both
  `FileRequest` cases and `LoadContext.working_dir` take the new
  `FileTreePath`. Make one with `FileTreePath::parse` or, for native Windows
  text, `FileTreePath::from_native`. The load parses the builder working
  directory and each file source one time, so `C:\cfg\app.toml` with the working
  directory `C:/proj` now loads `C:/cfg/app.toml`. A drive-relative path such
  as `C:app.toml`, or `\` in portable text, is the new configuration error
  `InvalidFilePath` with a `FilePathRule`.
- `EntryKind` has the new case `Inaccessible`. An exhaustive `match` on it must
  add the case.

### Added

- `moonrockz/moon-lander-core`: `AppName` and `TimeLimit` (for example `2m30s`),
  with smart constructors. `moonrockz/moon-lander-config` binds a `TimeLimit`
  from configuration text.
- `moonrockz/moon-lander-logging`: a bring-your-own `Logger` trait, six levels,
  immutable `LogEvent` values, `{Name}` message templates, `null_logger`,
  `MemoryLogger`, `min_level`, `fan_out` and `with_category`.
- `moonrockz/moon-lander-hosting`: the application host. It parses the
  arguments first with the standard flags, resolves the environment name, loads
  the configuration with the variable prefix and the starting settings, builds
  the services record, and runs the hooks in order with a lifetime, stop
  requests, cancellation checks, a bounded shutdown timeout, exit-code
  precedence and an error report. It has console drivers for native and js,
  with signal handling, and an embedded driver for wasm and wasm-gc. Mapped
  command-line options become the last configuration source.
- `FileTreePath` operations: `parent`, `name`, `child`, `join`, `resolve`,
  `root`, `is_within`, `common_dir`, `to_native` and `from_absolute`.
  `ConfigBuilder::given_file_paths` gives the source path texts as given.

### Fixed

- Workspace discovery on Windows no longer fails with an OS error on a locked
  entry such as `D:/pagefile.sys` at the drive root. A host adapter records an
  entry that it cannot inspect as `Inaccessible`; the load still reads it when it
  is a candidate, so its real error is not hidden. The directory of a file below a
  drive root is the drive root `C:/`, not the drive-relative `C:`.

## 0.3.0 - 2026-10-23

Moon-Lander changes the mediator publish policy and adds the async mediator
in the framework module. The shared workspace version moves to `0.3.0`, so
`moonrockz/notebooks` and `moonrockz/openrpc` are republished unchanged at
`0.3.0`. The framework module `moonrockz/moon-lander` is not published.

### Breaking changes

- `moonrockz/moon-lander/mediator`: `Topic::publish` calls every handler of
  the topic, in add order, also after a handler raises an error. After the
  last handler it raises one `MediatorError::PublishFailed(handlers~,
  failures~)`, also when only one handler fails. Before, publish stopped at
  the first handler that raised and passed that error out. A caller that
  caught the raw handler error catches `PublishFailed` instead and reads each
  error from `failures`. `Sender::send` does not change.
- `MediatorError` has the new cases `PublishFailed` and `TimedOut`. A
  `match` on `MediatorError` with no wildcard must add them.

### Added

- `PublishFailure`, one handler failure of a publish: the 1-based `position`
  of the handler and the `error` that it raised. `MediatorError::message`
  gives only the failure count, the handler count and the positions, not
  event values or the text of the wrapped errors.
- `moonrockz/moon-lander/mediator/async` (`@mediator_async`), the async
  mediator for `wasm`, `js` and `native`. It has typed async senders and
  topics, `publish` (one handler at a time) and `publish_concurrent` (all
  handlers in one task group), both with one `PublishFailed` in add order,
  and no fire-and-forget publish. A caller cancellation stops the running
  handlers and passes out; it is never a failure. Async middleware has the
  core helper names, with async `before` and `after` and a sync `finally_`
  that also runs during a cancellation. `timeout(after_ms)` cancels a slow
  step and raises the new core case `MediatorError::TimedOut(after_ms~)`,
  whose message is "Request timed out after N ms". `Sender::from_sync` and
  `Topic::from_sync` wrap core values with their middleware.

## 0.2.0 - 2026-10-22

Moon-Lander adds `moonrockz/openrpc` and a release workflow. The shared
workspace version moves to `0.2.0`, so `moonrockz/notebooks` is republished
unchanged at `0.2.0`.

### Added

- `moonrockz/openrpc`, a portable OpenRPC 1.3.2 and 1.4.x document
  library with no framework dependency. It reads strict JSON into a
  source-preserving CST and a typed AST, keeps exact number tokens and
  extensions, and writes canonical or pretty JSON. It models and checks
  draft-07 schema documents, including portable ECMAScript 2018 regex syntax,
  and resolves references only through explicit resources. Validation reports
  model, schema, reference, normative and pinned-artifact facets under the
  `Specification` and `MetaschemaCompatibility` profiles, with structured,
  ordered findings. Checked edits replace one value while keeping the rest of
  the source.
- A GitHub Actions release workflow publishes the public modules to
  mooncakes.io, verifies the published OpenRPC module from the public registry
  and creates the GitHub release.
- `moonrockz/moon-lander/mediator`, a synchronous mediator in the framework
  module: typed senders and topics, middleware with `before`, `after` and
  `finally_`, a context value, and `MediatorError::Rejected`. The compiler is
  the registry, so there is no text key and no runtime lookup. In `0.2.0`,
  `Topic::publish` stops at the first handler that raises. The framework
  module is not published.

## 0.1.0 - 2026-10-19

Moon-Lander now owns `moonrockz/notebooks`, migrated from Moonbase with its
Jupyter and DIB codecs, shared navigation, usage guides, acceptance suites
and property laws.

### Added

- Select Jupyter cells by MIME type in rich outputs and attachments.
- Use `MimeTyped` to require MIME lookup support in generic code.
- Inspect MIME support at runtime through `CellView`, including mixed Jupyter,
  DIB and consumer-defined cell collections.
- Read DIB metadata using `#!meta yaml`, `#!meta toml` and `#!meta ion`.
- Store shared metadata as immutable Ion values, preserving native types and
  defensively copying containers and annotations.
- Choose DIB metadata output with `MetadataOutput`. Automatic output uses JSON
  when it preserves the value and Ion otherwise.

### Breaking changes

- `Metadata.get(key)` returns an Ion value. Use `get_json(key)` for explicit
  JSON lookup, or inspect the native value's `kind()`.
- `Metadata.to_json()` and `get_json()` can raise `MetadataError::NotJson`.
  Use `to_ion()` and `Metadata::from_ion(value)` for the full native model.
- Jupyter notebook, cell and output JSON exports are fallible and report
  `FormatError`. Jupyter constructors reject metadata requiring Ion-only types.
- DIB reserves the format-qualified metadata selectors as kernel names.

The `moonrockz/notebooks` module name and package import paths are unchanged.
The framework module remains provisional. The workspace root and acceptance
test module are not published.
