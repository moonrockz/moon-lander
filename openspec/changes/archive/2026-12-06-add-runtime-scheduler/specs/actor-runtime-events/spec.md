## MODIFIED Requirements

### Requirement: Runtime event targets

Runtime event behavior SHALL be the same on wasm, js and native, and on wasm-gc under
a driver of the framework runtime module. The payload policy SHALL build and test on
wasm, wasm-gc, js and native.

#### Scenario: Event acceptance matrix

- **WHEN** the actor acceptance gate runs
- **THEN** it runs nonzero runtime event tests on wasm, wasm-gc, js and native, and payload policy tests on all four targets
