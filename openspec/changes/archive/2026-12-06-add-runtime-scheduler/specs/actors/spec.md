## MODIFIED Requirements

### Requirement: Supported runtime targets

Actor policy types SHALL build and test on wasm, wasm-gc, js and native. The async
runtime SHALL have the same public behavior on wasm, js and native, with explicit
event-loop requirements for wasm, and on wasm-gc under a driver of the framework
runtime module. With no driver on wasm-gc, an actor operation that waits MUST leave
its caller suspended and MUST NOT stop the program.
Examples SHALL compile as tests on every supported runtime target.

#### Scenario: Runtime acceptance matrix

- **WHEN** the actor acceptance gate runs
- **THEN** it runs nonzero actor tests on wasm, wasm-gc, js and native, and portable policy tests on all four targets

#### Scenario: Actor runtime on wasm-gc

- **WHEN** a sync test on wasm-gc starts an actor that replies after a wait of 50 ms, and asks it under the virtual-time driver
- **THEN** the reply arrives, the clock shows 50 ms, and the build holds no package of `moonbitlang/core/async`

#### Scenario: Unsupported runtime target

- **WHEN** a consumer asks an actor that waits for a timer on wasm-gc with no driver, in a command of `hosting.run_embedded`
- **THEN** the run ends with the typed suspension failure of the embedded host rather than with operations that abort at runtime
