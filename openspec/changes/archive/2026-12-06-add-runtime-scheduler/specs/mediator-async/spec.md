## ADDED Requirements

### Requirement: Timeout and topic operations wait under a driver on wasm-gc

On wasm-gc under a driver of the runtime module, the timeout middleware and both
publish operations SHALL have the behavior of wasm, js and native for a handler that
waits. A concurrent publish SHALL let its handlers overlap. The timeout middleware
SHALL end a slow step with the mediator timeout error. With no driver, a handler that
waits MUST stay the typed suspension failure of `hosting.run_embedded`.

#### Scenario: Handlers overlap on wasm-gc
- **WHEN** a topic has two handlers that each wait 10 ms, and a caller publishes concurrently under the virtual-time driver
- **THEN** the second handler starts before the first handler ends, and publish returns after both end, with the clock at 10 ms

#### Scenario: Failures in add order on wasm-gc
- **WHEN** during a concurrent publish under the virtual-time driver the third handler fails at 5 ms and the first handler fails at 10 ms
- **THEN** publish raises one mediator error that lists the failure at position 1 before the failure at position 3

#### Scenario: The handler is too slow on wasm-gc
- **WHEN** a sender has a 50 ms timeout middleware, its handler waits 1,000 ms, and a caller sends under the virtual-time driver
- **THEN** the handler stops before it ends, send raises a mediator timeout error that holds 50 ms, and the clock shows 50 ms

#### Scenario: A handler waits with no driver
- **WHEN** a handler waits for a timer during a concurrent publish in a command of `hosting.run_embedded` on wasm-gc
- **THEN** the run ends with the typed suspension failure, and the program does not stop
