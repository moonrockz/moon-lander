# logging-sinks Delta Specification

## ADDED Requirements

### Requirement: Context in formatted outputs
`LogRecord::capture` SHALL snapshot both context properties and template-bound
properties from the `LogEvent`. `format_json_line` (schema version 1) and
`format_json_object_line` (schema version 2) SHALL include context properties
in outer-to-inner order before template-bound properties under `properties`,
preserving JSON types and control-character escaping without changing the schema
version numbers.

#### Scenario: JSON Lines v1 includes context before event properties
- **WHEN** an event with context `[("RequestId", "req-42")]` and template `"Loaded {Count}"` with argument `3` is formatted with `format_json_line`
- **THEN** the decoded JSON line has `schemaVersion` equal to `1` and `properties` equal to `[{"name":"RequestId","value":"req-42"},{"name":"Count","value":3}]`

#### Scenario: Event without context keeps identical JSON Lines output
- **WHEN** an event with empty context is formatted with `format_json_line` or `format_json_object_line`
- **THEN** the output is byte-for-byte identical to the output before context enrichment

### Requirement: Opt-in console and text context rendering
Console and readable text formatting SHALL omit context properties by default so
existing console and text layouts stay unchanged. `ConsoleSink`, `FileSink`
(for `Text`), and the pure formatters SHALL provide an opt-in `include_context`
option (default `false`). When enabled on an event with non-empty context, the
renderer SHALL display context pairs in outer-to-inner order with control
characters escaped and, under `Theme::Literate`, with ANSI reset before line
end.

#### Scenario: Default console and text output stay unchanged
- **WHEN** an event with context `[("RequestId", "req-42")]` is written to a default `ConsoleSink` or default `Text` `FileSink`
- **THEN** the rendered line matches the layout without context

#### Scenario: Opt-in context rendering escapes terminal control characters
- **WHEN** `include_context=true` is enabled and an event has context `[("RequestId", "req-42"), ("Note", "\u{1b}[2J")]`
- **THEN** the rendered console and text output display both context entries with `\x1b` escaped and no raw caller escape sequence
