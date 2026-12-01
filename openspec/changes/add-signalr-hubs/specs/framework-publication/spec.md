# Spec Delta

## MODIFIED Requirements

### Requirement: Publish every framework library

The release SHALL publish the ten framework modules, moonrockz/notebooks,
moonrockz/openrpc, moonrockz/sigstore and moonrockz/signalr at one shared version.
Dependencies MUST publish first. Sibling imports MUST use that version without
local paths.

#### Scenario: Prepare a release

- **WHEN** GitHub Actions publishes an approved version change
- **THEN** all fourteen library modules publish in dependency order with exact sibling versions

#### Scenario: Actors candidate consumer

- **WHEN** the candidate archive gate checks actors outside the checkout with isolated caches
- **THEN** its policy consumer builds on wasm, wasm-gc, js and native, and its runtime consumer builds on wasm, js and native without workspace overrides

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
