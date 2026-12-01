# Spec Delta

## MODIFIED Requirements

### Requirement: Framework module set

The workspace SHALL provide ten framework modules: `moonrockz/moon-lander-<name>`
in `pkgs/<name>` for core, logging, config, mediator, hosting,
logging-hosting-async, actors, moonx and hubs, and `moonrockz/moon-lander` in
`pkgs/lander`. Each MUST be a member of `moon.work`.

#### Scenario: Members of the workspace

- **WHEN** `mise run validate` reads `moon.work`
- **THEN** it finds the ten framework modules in their folders, each with a `moon.mod` that gives its module name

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

### Requirement: One version for the framework modules

The ten framework modules and `moonrockz/signalr` SHALL have the version of the
root `moon.mod`. Each import of one of these modules by another MUST use that
version.

#### Scenario: Version drift

- **WHEN** `pkgs/mediator/moon.mod` has another version than the root `moon.mod`
- **THEN** `mise run validate:versions` fails and names the file and both versions

#### Scenario: Set the version

- **WHEN** a maintainer runs `moonx scripts/versions.mbtx set 0.4.0`
- **THEN** the ten framework modules, `moonrockz/signalr` and each import of one by another get `0.4.0`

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

## ADDED Requirements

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
