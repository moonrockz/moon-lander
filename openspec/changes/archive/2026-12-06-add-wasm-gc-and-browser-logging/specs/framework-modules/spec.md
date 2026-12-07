## MODIFIED Requirements

### Requirement: Dependency direction

Config SHALL import only core and logging; logging-hosting-async and mediator only
core, logging and runtime; actors only core and runtime; hosting only core, logging,
config and logging-hosting-async; the umbrella only those eight modules. Core and
logging MUST import only core standard packages. Actors MUST use no external package
except `moonrockz/ion/ion`. Moonx MUST import no framework module or canonical async,
and no framework module MAY import moonx.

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

- **WHEN** an isolated consumer imports `moonrockz/moon-lander-logging-hosting-async/runtime` or `moonrockz/moon-lander-logging-hosting-async/session`
- **THEN** its resolved dependencies contain neither `moonrockz/moon-lander-config` nor `moonrockz/moon-lander-hosting`

#### Scenario: Logging runtime imports against the direction

- **WHEN** the `moon.mod` of `pkgs/logging-hosting-async` imports configuration or hosting
- **THEN** `mise run validate` fails and names both modules

#### Scenario: Logging runtime imports the runtime module

- **WHEN** the `moon.mod` of `pkgs/logging-hosting-async` imports `moonrockz/moon-lander-runtime`
- **THEN** `mise run validate` accepts the import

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

### Requirement: Runtime dependency direction

The runtime module SHALL import no module except the MoonBit core library. Its kernel
package MUST NOT import `moonbitlang/core/async`. Its root package SHALL import
`moonbitlang/core/async` only on native, js and wasm. No framework module except
mediator, logging-hosting-async, actors and the umbrella SHALL import the runtime
module.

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
