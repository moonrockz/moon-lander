## ADDED Requirements

### Requirement: Timeout and topic operations run on wasm-gc without an event loop

On wasm-gc, the timeout middleware and both publish operations SHALL run a
handler that does not wait to its end, with no event loop. They SHALL give the
same replies, errors, handler order and combined publish error as on wasm, js
and native. A handler that waits MUST stay the typed suspension failure of
`hosting.run_embedded` and MUST NOT appear as complete.

#### Scenario: Sequential publish on wasm-gc
- **WHEN** an embedded command on wasm-gc publishes sequentially to a topic of three handlers that do not wait, and the second handler raises an error
- **THEN** the three handlers run one time each in add order, and publish raises one mediator error that lists the failure at position 2 of 3

#### Scenario: Concurrent publish on wasm-gc
- **WHEN** an embedded command on wasm-gc publishes concurrently to a topic of three handlers that do not wait, and the first and the third handler raise an error
- **THEN** the three handlers run one time each in add order, and publish raises one mediator error that lists the failure at position 1 before the failure at position 3

#### Scenario: Topic middleware and a wrapped core topic on wasm-gc
- **WHEN** an embedded command on wasm-gc publishes to a topic that has before, after and finally middleware, and to a wrapped core topic whose handler raises an error
- **THEN** the middleware runs in attach order around the handlers of each publish, and the core publish error passes out unchanged

#### Scenario: Timeout middleware on wasm-gc
- **WHEN** an embedded command on wasm-gc sends through a sender that has a 1 ms timeout middleware, and the handler does not wait
- **THEN** send gives the handler reply, or passes the handler error out unchanged, and raises no mediator timeout error

#### Scenario: A handler waits on wasm-gc
- **WHEN** the first of two handlers waits during a concurrent publish in an embedded command on wasm-gc
- **THEN** the second handler runs to its end, the run ends with the typed suspension failure, and a later resume of the first handler does not change that result

## MODIFIED Requirements

### Requirement: Same async behavior on wasm, js and native

The existing async sender, middleware, timeout and topic APIs SHALL retain the
same behavior on wasm, js and native. Each public operation SHALL also build on
wasm-gc without requiring an event loop.
A selected acceptance leg that runs zero tests MUST NOT count as a pass.

#### Scenario: The acceptance suite on each target
- **WHEN** the existing async acceptance suite runs on wasm, js and native
- **THEN** its supported API, timeout behavior and results remain unchanged and each selected leg runs more than zero tests

#### Scenario: A four-target package imports public async composition
- **WHEN** a scratch consumer imports the public sender and before/after/finally middleware
- **THEN** planning and compilation succeed on wasm, wasm-gc, js and native without a copied mediator or unpublished dependency

#### Scenario: A four-target package uses each public operation
- **WHEN** a package without a target condition builds a topic, publishes sequentially and concurrently, and puts the timeout middleware on a sender
- **THEN** compilation succeeds on wasm, wasm-gc, js and native
