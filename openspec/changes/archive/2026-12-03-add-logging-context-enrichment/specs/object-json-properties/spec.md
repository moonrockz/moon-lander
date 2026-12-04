# object-json-properties Delta Specification

## ADDED Requirements

### Requirement: Context property precedence in named JSON
When `format_json_object_line` (schema version 2) renders a `LogRecord`, it
SHALL evaluate context properties in outer-to-inner order before template-bound
properties. Event template properties SHALL win over inner context properties,
inner context SHALL win over outer context, and `duplicateProperties[name]`
SHALL retain every occurrence in that order. Context property names SHALL stay
inside `properties` and SHALL not overwrite record metadata.

#### Scenario: Event property overrides inner context and outer context
- **WHEN** an event has outer context `("Target", "native")`, inner context `("Target", "js")`, and template property `("Target", "wasm")` and is rendered with `format_json_object_line`
- **THEN** `properties.Target` is `"wasm"` and `duplicateProperties.Target` is `["native", "js", "wasm"]`

#### Scenario: Unique context properties do not create duplicateProperties
- **WHEN** an event has context `("RequestId", "req-42")` and template property `("Count", 3)` and is rendered with `format_json_object_line`
- **THEN** `properties` is `{"RequestId":"req-42","Count":3}` and `duplicateProperties` is omitted

#### Scenario: Context property named level cannot overwrite record metadata
- **WHEN** an event at `Information` has context `("level", "custom")` and is rendered with `format_json_object_line`
- **THEN** top-level `level` remains `"Information"` and `properties.level` is `"custom"`
