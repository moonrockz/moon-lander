# framework-modules Specification

## Purpose
Framework modules divide Moon-Lander into separate MoonBit modules, so that an
application imports only the parts it uses and shared domain types sit below every
module that uses them.

## Requirements

### Requirement: Framework module set

The workspace SHALL provide eleven framework modules: `moonrockz/moon-lander-<name>`
in `pkgs/<name>` for core, logging, config, mediator, hosting,
logging-hosting-async, actors, moonx, hubs and plugins, and `moonrockz/moon-lander` in
`pkgs/lander`. Each MUST be a member of `moon.work`.

#### Scenario: Members of the workspace

- **WHEN** `mise run validate` reads `moon.work`
- **THEN** it finds the eleven framework modules in their folders, each with a `moon.mod` that gives its module name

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

### Requirement: Main package at the module root

The main package of each framework module SHALL be the root package of the module.
Other packages of the module SHALL be below it, for example
`moonrockz/moon-lander-config/conventions` and `moonrockz/moon-lander-hosting/console`.

#### Scenario: Configuration core path

- **WHEN** an application imports `moonrockz/moon-lander-config`
- **THEN** it gets the configuration builder, sources, binding and errors

#### Scenario: Format parser path

- **WHEN** an application imports `moonrockz/moon-lander-config/parsers/yaml`
- **THEN** it gets the YAML format descriptor

#### Scenario: Async mediator path

- **WHEN** an application imports `moonrockz/moon-lander-mediator/async`
- **THEN** it gets the async senders, topics and middleware

### Requirement: Dependency direction

Config, mediator and logging-hosting-async SHALL import only core and logging;
actors only core; hosting only core, logging, config and logging-hosting-async;
the umbrella only those seven modules. Core and logging MUST import only core
standard packages. Actors MUST use no external package except `moonrockz/ion/ion`.
Moonx MUST import no framework module or canonical async. Other framework modules
MUST NOT import moonx.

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

### Requirement: One version for the framework modules

The eleven framework modules and `moonrockz/signalr` SHALL have the version of the
root `moon.mod`. Each import of one of these modules by another MUST use that
version.

#### Scenario: Version drift

- **WHEN** `pkgs/mediator/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Set the version

- **WHEN** a maintainer runs `moonx scripts/versions.mbtx set 0.4.0`
- **THEN** the eleven framework modules, `moonrockz/signalr` and each import of one by another get `0.4.0`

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

### Requirement: Shared names live in core

The application name SHALL be a core type with the same rules as before the move. The
host builder MUST take the core type. A module below hosting MUST be able to use the
type without an import of hosting.

#### Scenario: Host builder takes the core name

- **WHEN** an application parses `acme` as a core application name and gives it to the host builder
- **THEN** the builder accepts it without a conversion

#### Scenario: Configuration can use the name

- **WHEN** a package of `moonrockz/moon-lander-config` imports the core application name
- **THEN** it builds, and `moonrockz/moon-lander-config` does not import `moonrockz/moon-lander-hosting`

#### Scenario: Application name error

- **WHEN** an application parses `9acme` as an application name
- **THEN** the parse fails with a core error that holds the text `9acme` and the rule that the first character must be an ASCII letter, as an enum case and not only as message text

### Requirement: One async runtime

Library, test and fixture modules SHALL use `moonbitlang/core/async` for async work.
No workspace member except the unpublished docs tool `apps/site` MAY import the
standalone `moonbitlang/async` module.

#### Scenario: A member imports the standalone async module

- **WHEN** the `moon.mod` of `pkgs/actors`, `pkgs/hosting` or `tests` imports `moonbitlang/async`
- **THEN** `mise run validate` fails, names the member and names `moonbitlang/core/async` as the replacement

#### Scenario: The docs tool imports the standalone async module

- **WHEN** the `moon.mod` of `apps/site` imports `moonbitlang/async`
- **THEN** `mise run validate` accepts that import

### Requirement: Hubs and SignalR dependency direction

Hubs SHALL import only core, logging, actors, hosting and `moonrockz/signalr`. Only
its `hosting` package MAY import hosting. No other framework module MAY import
hubs. `moonrockz/signalr` MUST import no Moon-Lander module and no external module
except the MoonBit core library.

#### Scenario: Hubs imports SignalR and actors

- **WHEN** `pkgs/hubs/moon.mod` imports `moonrockz/signalr`, core, logging, actors and hosting, and only `moonrockz/moon-lander-hubs/hosting` imports a hosting package
- **THEN** `mise run validate` accepts the imports

#### Scenario: Hubs root imports hosting

- **WHEN** a package of `pkgs/hubs` other than `hosting` imports a hosting package
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: Another framework module imports hubs

- **WHEN** the umbrella or hosting imports `moonrockz/moon-lander-hubs`
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Hubs imports the Moonx module

- **WHEN** `pkgs/hubs/moon.mod` imports `moonrockz/moon-lander-moonx`
- **THEN** dependency validation fails and names both modules

#### Scenario: SignalR imports a framework module

- **WHEN** `pkgs/signalr/moon.mod` imports a `moonrockz/moon-lander` module
- **THEN** `mise run validate` fails and names both modules

### Requirement: Plugins dependency direction

Plugins SHALL import only core, logging, hosting and `moonrockz/extism` at an exact
version. Only its `hosting` package MAY import hosting, and only its `wasm` package MAY
import `moonrockz/extism`. No other framework module MAY import plugins.

#### Scenario: Plugins imports its permitted modules

- **WHEN** `pkgs/plugins/moon.mod` imports core, logging, hosting and `moonrockz/extism`, and only the named packages use hosting and Extism
- **THEN** `mise run validate` accepts the imports

#### Scenario: Plugins root imports hosting

- **WHEN** a package of `pkgs/plugins` other than `hosting` imports a hosting package
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: Native plugin support imports the wasm engine

- **WHEN** a package of `pkgs/plugins` other than `wasm` imports a `moonrockz/extism` package
- **THEN** `mise run validate` fails and names the package and the import

#### Scenario: Another framework module imports plugins

- **WHEN** the umbrella or hosting imports `moonrockz/moon-lander-plugins`
- **THEN** `mise run validate` fails and names both modules
