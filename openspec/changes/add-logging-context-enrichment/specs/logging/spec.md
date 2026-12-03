# logging Delta Specification

## MODIFIED Requirements

### Requirement: Structured log events
A log event SHALL be an immutable value that holds the level, an optional
category, the message template text, the template-bound property values as an
ordered list of name and value pairs, optional enriched context property values
as an ordered list of name and value pairs, and an optional error. Property and
context values SHALL be structured JSON values, not text.

#### Scenario: Event keeps a number as a number
- **WHEN** code writes the template `"Loaded {Count} files"` with the argument `3`
- **THEN** the event property `Count` is the JSON number 3, not the text `"3"`

#### Scenario: Event keeps a nested value
- **WHEN** code writes the template `"Saved {Order}"` with a JSON object argument that holds the fields `id` and `total`
- **THEN** the event property `Order` is the same JSON object with both fields

#### Scenario: A change to the read properties does not change the event
- **WHEN** a reader of a kept event removes all its properties, and changes a JSON object in a property value
- **THEN** the next read of the same event gives the original properties and the original message

#### Scenario: A change to an argument does not change the event
- **WHEN** code writes the template `"Saved {Items}"` with a JSON array argument `[1, 2]`, and then adds `3` to that array
- **THEN** the message of the kept event is `"Saved [1,2]"`

#### Scenario: A change to read context does not change the event
- **WHEN** a reader mutates an array or object returned by `context()` or `all_properties()`
- **THEN** the next read of the same event returns the original context values unchanged

## ADDED Requirements

### Requirement: Explicit context enrichment
The package SHALL provide non-raising combinators `with_property` and
`with_properties` (and a lexical `scoped` helper) that return a derived logger
attaching structured `(String, Json)` pairs to each event it forwards. Nested
enrichment wrappers SHALL preserve outer-to-inner order. Mutating input arrays
or JSON values after wrapping SHALL not mutate the derived logger or any
recorded event. Enrichment wrappers SHALL forward `enabled` and `enabled_for`
checks unchanged to their inner logger.

#### Scenario: Nested enrichment preserves outer-to-inner order
- **WHEN** an in-memory logger is wrapped with `with_property("Tenant", "acme")` and then with `with_properties([("RequestId", "req-42"), ("Step", 1)])`, and code writes an `Information` event
- **THEN** `event.context()` returns `[("Tenant", "acme"), ("RequestId", "req-42"), ("Step", 1)]` and `event.properties()` returns only the event's template-bound properties

#### Scenario: Mutating caller inputs does not affect the enricher
- **WHEN** code passes a mutable JSON array `[1, 2]` to `with_property("Ids", items)`, mutates `items` to `[1, 2, 3]`, and then logs an event
- **THEN** the recorded event context holds `[1, 2]`

#### Scenario: Lexical scoped helper runs with enriched logger
- **WHEN** code calls `scoped(logger, [("RequestId", "req-9")], log => log.info("Handled", []))` and then logs `"Outside"` on `logger`
- **THEN** the first event carries `RequestId` equal to `"req-9"` and the second event has empty context

### Requirement: Template isolation from context
Context properties SHALL stay separate from template-bound properties when
rendering `message()` and `segments()`. A context property SHALL never replace
a template-bound hole value and SHALL never fill a hole whose positional
argument was omitted. `all_properties()` SHALL return context properties in
outer-to-inner order followed by template-bound properties in hole order.

#### Scenario: Context property with same name does not alter rendered message
- **WHEN** a logger enriched with `with_property("Target", "linux")` writes `"Building {Target}"` with argument `"wasm"`
- **THEN** `event.message()` is `"Building wasm"`, `event.segments()` binds `Target` to `"wasm"`, `event.context()` holds `[("Target", "linux")]`, and `event.all_properties()` holds `[("Target", "linux"), ("Target", "wasm")]`

#### Scenario: Context property does not fill an unbound template hole
- **WHEN** a logger enriched with `with_property("Target", "linux")` writes `"Building {Target}"` with no arguments
- **THEN** `event.message()` stays `"Building {Target}"`, `event.properties()` is empty, and `event.context()` holds `[("Target", "linux")]`
