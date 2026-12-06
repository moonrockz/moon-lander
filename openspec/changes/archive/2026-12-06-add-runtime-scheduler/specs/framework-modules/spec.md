## ADDED Requirements

### Requirement: Runtime dependency direction

The runtime module SHALL import no module except the MoonBit core library. Its kernel
package MUST NOT import `moonbitlang/core/async`. Its root package SHALL import
`moonbitlang/core/async` only on native, js and wasm. No framework module except
mediator, actors and the umbrella SHALL import the runtime module.

#### Scenario: Runtime has no third-party dependency
- **WHEN** a consumer module imports only `moonrockz/moon-lander-runtime`
- **THEN** its resolved dependencies hold no module except `moonrockz/moon-lander-runtime`

#### Scenario: Runtime imports a framework module
- **WHEN** the `moon.mod` of `pkgs/runtime` imports `moonrockz/moon-lander-core`
- **THEN** `mise run validate` fails and names both modules

#### Scenario: The kernel imports the core async library
- **WHEN** the kernel package of `pkgs/runtime` imports `moonbitlang/core/async`
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: The root package imports the core async library on wasm-gc
- **WHEN** the root package of `pkgs/runtime` imports `moonbitlang/core/async` without a target condition that excludes wasm-gc
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: A module above imports the runtime module
- **WHEN** the `moon.mod` of `pkgs/hosting` imports `moonrockz/moon-lander-runtime`
- **THEN** `mise run validate` fails and names both modules

### Requirement: Compiler async intrinsics stay in named files

A function bound to a compiler async intrinsic SHALL exist, outside test files, only
in the kernel package of the runtime module, in the embedded run of hosting and in
the frozen Moonx runtime. Other library code MUST use the runtime module or
`moonbitlang/core/async`.

#### Scenario: A library binds an intrinsic
- **WHEN** a file of `pkgs/actors` that is not a test file declares a function bound to `%async.suspend`
- **THEN** `mise run validate` fails and names the file and the intrinsic

#### Scenario: The permitted files bind intrinsics
- **WHEN** the kernel package of `pkgs/runtime`, `pkgs/hosting/run.embedded.mbt` and the frozen Moonx runtime bind compiler async intrinsics
- **THEN** `mise run validate` accepts them

## MODIFIED Requirements

### Requirement: Framework module set

The workspace SHALL provide twelve framework modules: `moonrockz/moon-lander-<name>`
in `pkgs/<name>` for core, logging, config, mediator, hosting,
logging-hosting-async, actors, moonx, hubs, plugins and runtime, and
`moonrockz/moon-lander` in `pkgs/lander`. Each MUST be a member of `moon.work`.

#### Scenario: Members of the workspace

- **WHEN** `mise run validate` reads `moon.work`
- **THEN** it finds the twelve framework modules in their folders, each with a `moon.mod` that gives its module name

#### Scenario: Old package paths are gone

- **WHEN** a package imports `moonrockz/moon-lander/config` or `moonrockz/moon-lander/hosting`
- **THEN** the build fails, because the module `moonrockz/moon-lander` has no such package

#### Scenario: Logging module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/logging`
- **THEN** `mise run validate` fails and names the folder `pkgs/logging`

#### Scenario: Optional logging runtime module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/logging-hosting-async`
- **THEN** `mise run validate` fails and names the folder `pkgs/logging-hosting-async`

#### Scenario: Optional actors module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/actors`
- **THEN** `mise run validate` fails and names the folder `pkgs/actors`

#### Scenario: Optional Moonx module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/moonx`
- **THEN** `mise run validate` fails and names the folder `pkgs/moonx`

#### Scenario: Optional hubs module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/hubs`
- **THEN** `mise run validate` fails and names the folder `pkgs/hubs`

#### Scenario: Optional plugins module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/plugins`
- **THEN** `mise run validate` fails and names the folder `pkgs/plugins`

#### Scenario: Runtime module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/runtime`
- **THEN** `mise run validate` fails and names the folder `pkgs/runtime`

### Requirement: Dependency direction

Config and logging-hosting-async SHALL import only core and logging; mediator only
core, logging and runtime; actors only core and runtime; hosting only core, logging,
config and logging-hosting-async; the umbrella only those eight modules. Core and
logging MUST import only core standard packages. Actors MUST use no external package
except `moonrockz/ion/ion`. Moonx MUST import no framework module or canonical async.
Other framework modules MUST NOT import moonx.

#### Scenario: Mediator without configuration parsers

- **WHEN** a consumer module imports only `moonrockz/moon-lander-mediator`
- **THEN** its resolved dependencies hold no TOML, YAML, JSON5 or Ion module

#### Scenario: Core has no third-party dependency

- **WHEN** a consumer module imports only `moonrockz/moon-lander-core`
- **THEN** its resolved dependencies hold no module except `moonrockz/moon-lander-core`

#### Scenario: Logging has no third-party dependency

- **WHEN** a consumer module imports only `moonrockz/moon-lander-logging`
- **THEN** its resolved dependencies hold no module except `moonrockz/moon-lander-logging`

#### Scenario: Import against the direction

- **WHEN** the `moon.mod` of `pkgs/config` imports `moonrockz/moon-lander-hosting`
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Logging imports a framework module

- **WHEN** the `moon.mod` of `pkgs/logging` imports `moonrockz/moon-lander-core`
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Core imports a third-party module

- **WHEN** the `moon.mod` of `pkgs/core` imports `moonrockz/ion`
- **THEN** `mise run validate` fails and names the module

#### Scenario: Logging imports a third-party module

- **WHEN** the `moon.mod` of `pkgs/logging` imports `moonbitlang/async`
- **THEN** `mise run validate` fails and names the module

#### Scenario: Standalone async sinks do not resolve the application host

- **WHEN** an isolated consumer imports `moonrockz/moon-lander-logging-hosting-async/runtime`
- **THEN** its resolved dependencies contain neither `moonrockz/moon-lander-config` nor `moonrockz/moon-lander-hosting`

#### Scenario: Logging runtime imports against the direction

- **WHEN** the `moon.mod` of `pkgs/logging-hosting-async` imports configuration or hosting
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Hosting uses the standalone logging runtime

- **WHEN** `pkgs/hosting` imports `moonrockz/moon-lander-logging-hosting-async`
- **THEN** dependency validation accepts that direction and the logging runtime module does not import hosting

#### Scenario: Standalone actor consumer

- **WHEN** an isolated consumer imports `moonrockz/moon-lander-actors/runtime`
- **THEN** its dependency graph has no hosting, config, mediator or logging module and no TOML, YAML or JSON5 module

#### Scenario: Actors imports Ion

- **WHEN** `pkgs/actors/moon.mod` imports `moonrockz/ion` and an actors package imports `moonrockz/ion/ion`
- **THEN** `mise run validate` accepts both imports

#### Scenario: Actors imports an Ion encoding package

- **WHEN** a package of `pkgs/actors` imports `moonrockz/ion/text` or another Ion package than `moonrockz/ion/ion`
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: Actors imports another external module

- **WHEN** `pkgs/actors/moon.mod` imports an external module other than `moonrockz/ion`
- **THEN** `mise run validate` fails and names the module

#### Scenario: Actors imports against the direction

- **WHEN** `pkgs/actors/moon.mod` imports hosting or mediator
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Canonical runtime enters the Moonx module

- **WHEN** the Moonx module imports canonical async or a framework module
- **THEN** dependency validation fails and names both modules

#### Scenario: Umbrella imports the optional Moonx runtime

- **WHEN** the umbrella or another framework module imports the Moonx module
- **THEN** dependency validation fails before canonical and compatibility runtimes can be combined

#### Scenario: Mediator and actors import the runtime module

- **WHEN** the `moon.mod` of `pkgs/mediator` and the `moon.mod` of `pkgs/actors` import `moonrockz/moon-lander-runtime`
- **THEN** `mise run validate` accepts both imports

### Requirement: One version for the framework modules

The twelve framework modules and `moonrockz/signalr` SHALL have the version of the
root `moon.mod`. Each import of one of these modules by another MUST use that
version.

#### Scenario: Version drift

- **WHEN** `pkgs/mediator/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Set the version

- **WHEN** a maintainer runs `moonx scripts/versions.mbtx set 0.4.0`
- **THEN** the twelve framework modules, `moonrockz/signalr` and each import of one by another get `0.4.0`

#### Scenario: Optional logging runtime version drift

- **WHEN** `pkgs/logging-hosting-async/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Actors version drift

- **WHEN** `pkgs/actors/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Moonx version drift

- **WHEN** `pkgs/moonx/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Hubs version drift

- **WHEN** `pkgs/hubs/moon.mod` or `pkgs/signalr/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Plugins version drift

- **WHEN** `pkgs/plugins/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Runtime version drift

- **WHEN** `pkgs/runtime/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

### Requirement: One async runtime

Library, test and fixture modules SHALL use `moonbitlang/core/async`, or the runtime
module that selects it, for async work. No workspace member except the unpublished
docs tool `apps/site` MAY import the standalone `moonbitlang/async` module.

#### Scenario: A member imports the standalone async module

- **WHEN** the `moon.mod` of `pkgs/actors`, `pkgs/hosting` or `tests` imports `moonbitlang/async`
- **THEN** `mise run validate` fails, names the member and names `moonbitlang/core/async` as the replacement

#### Scenario: The docs tool imports the standalone async module

- **WHEN** the `moon.mod` of `apps/site` imports `moonbitlang/async`
- **THEN** `mise run validate` accepts that import

#### Scenario: A library uses the runtime module for async work

- **WHEN** a package of `pkgs/actors` imports `moonrockz/moon-lander-runtime` for its tasks and timers
- **THEN** `mise run validate` accepts that import
