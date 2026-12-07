# framework-modules Delta Specification

## MODIFIED Requirements

### Requirement: Framework module set

The workspace SHALL provide thirteen framework modules:
`moonrockz/moon-lander-<name>` in `pkgs/<name>` for core, logging, config,
mediator, hosting, logging-hosting-async, actors, moonx, hubs, plugins,
eventing and runtime, and `moonrockz/moon-lander` in `pkgs/lander`. Each MUST
be a member of `moon.work`.

#### Scenario: Members of the workspace

- **WHEN** `mise run validate` reads `moon.work`
- **THEN** it finds the thirteen framework modules in their folders, each with a `moon.mod` that gives its module name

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

#### Scenario: Optional eventing module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/eventing`
- **THEN** `mise run validate` fails and names the folder `pkgs/eventing`

#### Scenario: Runtime module is missing from the workspace

- **WHEN** `moon.work` does not list `./pkgs/runtime`
- **THEN** `mise run validate` fails and names the folder `pkgs/runtime`

### Requirement: One version for the framework modules

The thirteen framework modules and `moonrockz/signalr` SHALL have the version of
the root `moon.mod`. Each import of one of these modules by another MUST use
that version.

#### Scenario: Version drift

- **WHEN** `pkgs/mediator/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Set the version

- **WHEN** a maintainer runs `moonx scripts/versions.mbtx set 0.4.0`
- **THEN** the thirteen framework modules, `moonrockz/signalr` and each import of one by another get `0.4.0`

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

#### Scenario: Eventing version drift

- **WHEN** `pkgs/eventing/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Runtime version drift

- **WHEN** `pkgs/runtime/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

### Requirement: Runtime dependency direction

The runtime module SHALL import no module except the MoonBit core library. Its
kernel package MUST NOT import `moonbitlang/core/async`. Its root package SHALL
import `moonbitlang/core/async` only on native, js and wasm. No framework module
except mediator, logging-hosting-async, actors, eventing and the umbrella SHALL
import the runtime module.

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

#### Scenario: Eventing imports the runtime module

- **WHEN** the `moon.mod` of `pkgs/eventing` imports `moonrockz/moon-lander-runtime` and only `pkgs/eventing/hosting` imports a runtime package
- **THEN** `mise run validate` accepts the import

#### Scenario: A module above imports the runtime module

- **WHEN** the `moon.mod` of `pkgs/hosting` imports `moonrockz/moon-lander-runtime`
- **THEN** `mise run validate` fails and names both modules

## ADDED Requirements

### Requirement: Eventing dependency direction

Eventing SHALL import only core, logging, runtime, mediator, actors, hosting,
and `moonrockz/eventing` at an exact version. Within `pkgs/eventing`, only
`mediator` MAY import mediator, only `actors` MAY import actors, and only
`hosting` MAY import hosting or runtime. No other framework module MAY import
eventing.

#### Scenario: Eventing imports its permitted modules

- **WHEN** `pkgs/eventing/moon.mod` imports core, logging, runtime, mediator, actors, hosting, and `moonrockz/eventing@0.1.0`, and each subpackage imports only its permitted bridge targets
- **THEN** `mise run validate` accepts the imports

#### Scenario: Eventing root imports a bridge module

- **WHEN** `pkgs/eventing/moon.pkg` imports mediator, actors, hosting, or runtime
- **THEN** `mise run validate` fails and names the package and the disallowed import

#### Scenario: Eventing subpackages stay isolated from sibling bridges

- **WHEN** `pkgs/eventing/mediator/moon.pkg` imports actors, hosting, or runtime, or `pkgs/eventing/actors/moon.pkg` imports mediator, hosting, or runtime, or `pkgs/eventing/hosting/moon.pkg` imports mediator or actors
- **THEN** `mise run validate` fails and names the package and the disallowed import

#### Scenario: Eventing imports an unpermitted external module

- **WHEN** `pkgs/eventing/moon.mod` imports an external module other than `moonrockz/eventing`
- **THEN** `mise run validate` fails and names the module

#### Scenario: Another framework module imports eventing

- **WHEN** the umbrella, hosting, mediator, or actors imports `moonrockz/moon-lander-eventing`
- **THEN** `mise run validate` fails and names both modules
