# Spec Delta

## MODIFIED Requirements

### Requirement: Publish every framework library

The release SHALL publish the fourteen framework modules, moonrockz/notebooks,
moonrockz/openrpc, moonrockz/sigstore and moonrockz/signalr at one shared
version. Dependencies MUST publish first. Sibling imports MUST use that version
without local paths.

#### Scenario: Prepare a release

- **WHEN** GitHub Actions publishes an approved version change
- **THEN** all eighteen library modules publish in dependency order with exact sibling versions

#### Scenario: Diagnostics candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-diagnostics` outside the checkout with isolated caches
- **THEN** a consumer importing its root, `span`, `location`, `render`, and `json` packages builds on wasm, wasm-gc, js, and native without workspace overrides and pulls no configuration, format, async, or Ion module

#### Scenario: Actors candidate consumer

- **WHEN** the candidate archive gate checks actors outside the checkout with isolated caches
- **THEN** its policy consumer and its runtime consumer build on wasm, wasm-gc, js and native without workspace overrides

#### Scenario: Optional Moonx candidate consumer

- **WHEN** the candidate archive gate checks the Moonx module outside the checkout with isolated caches
- **THEN** its portable policy consumer builds on all four targets and its process driver builds on its declared targets without canonical async in the parent executable

#### Scenario: Sigstore candidate consumer

- **WHEN** the candidate archive gate checks sigstore outside the checkout with isolated caches
- **THEN** a consumer that verifies one vendored bundle builds on wasm, wasm-gc, js and native without workspace overrides

#### Scenario: SignalR candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/signalr` outside the checkout with isolated caches
- **THEN** its protocol consumer builds on wasm, wasm-gc, js and native, its server consumer builds on native and wasm, and its client consumer builds on native and js, without workspace overrides

#### Scenario: Hubs candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-hubs` outside the checkout with isolated caches
- **THEN** a consumer that hosts one hub builds on native and wasm, and its resolved dependencies hold no Moonx module

#### Scenario: Plugins candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-plugins` outside the checkout with isolated caches
- **THEN** its contract consumer builds on wasm, wasm-gc, js and native, its wasm plugin consumer builds on native and js, and its native plugin consumer builds on native with no Zig, without workspace overrides

#### Scenario: Eventing candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-eventing` outside the checkout with isolated caches
- **THEN** consumers importing its root, `mediator`, `actors`, and `hosting` packages build on wasm, wasm-gc, js, and native without workspace overrides and pull no Moonx or UI module

#### Scenario: Runtime candidate consumer

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-runtime` outside the checkout with isolated caches
- **THEN** its kernel consumer and its contract consumer build on wasm, wasm-gc, js and native, and its driver consumer builds on wasm-gc, without workspace overrides

#### Scenario: Logging session and browser candidate consumers

- **WHEN** the candidate archive gate checks `moonrockz/moon-lander-logging-hosting-async` outside the checkout with isolated caches
- **THEN** its settings and `session` consumers build on wasm, wasm-gc, js and native, its `browser` consumer builds on js and wasm-gc, and its OS `runtime` consumer builds on native, wasm and js without workspace overrides
