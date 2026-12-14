# diagnostics-codecs Specification

## Purpose

Defines versioned lossless canonical JSON and JSONL codecs, bidirectional LSP 3.17 and MEP diagnostic mapping, and SARIF 2.1.0 log emission over `moonbitlang/core/json`.

## Requirements

### Requirement: Lossless canonical JSON and JSONL round-trip codecs

The codecs package SHALL encode and decode diagnostics and diagnostic bags using a versioned canonical JSON format (`schema_version: 1`) and line-delimited JSONL without losing any field, location variant, suppression record, suggestion edit, or `data` payload, and SHALL return typed decode errors for malformed inputs.

#### Scenario: Round-trip every location variant and metadata field

- **WHEN** a `DiagnosticBag` containing `Source`, `DocumentPath`, `Logical`, `Entry`, and `Composite` diagnostics (including `Danger`, `Suppression`, `Suggestion` with `TextEdit`, and `data: Json`) is encoded to canonical JSON or JSONL and decoded back
- **THEN** the decoded values equal the originals on all four targets (`wasm`, `wasm-gc`, `js`, `native`)

#### Scenario: Reject unsupported schema version or invalid fields

- **WHEN** the decoder receives JSON with an unsupported `schema_version`, an invalid `Code`, or an out-of-range coordinate
- **THEN** decoding fails with a typed codec error naming the field and violated rule

### Requirement: Bidirectional LSP 3.17 and MEP diagnostic conversion

The codecs package SHALL convert diagnostics to and from LSP 3.17 `Diagnostic` JSON using 0-based `(line, utf16 character)` positions, LSP severities `1..4`, `code`, optional `codeDescription.href`, `source`, `message`, `relatedInformation`, and `data`, with a lossless MEP preservation mode for `Danger`, suppression, and non-source locations.

#### Scenario: Convert source diagnostic to LSP 3.17 UTF-16 range

- **WHEN** a diagnostic with a UTF-8 byte span spanning a non-BMP emoji is converted to LSP 3.17 JSON using `SourceProvider`
- **THEN** the emitted `range` uses 0-based lines and exact 0-based UTF-16 character offsets and maps `Error` and `Danger` to `1`, `Warning` to `2`, `Info` to `3`, and `Hint` to `4`

#### Scenario: Round-trip MEP diagnostic without losing metadata

- **WHEN** a diagnostic with `Severity::Danger`, `Suppression`, secondary labels, and custom `data` is encoded with lossless MEP metadata and decoded back from LSP JSON
- **THEN** the original severity, suppression state, related labels, and custom `data` are restored accurately

### Requirement: SARIF 2.1.0 log emission

The codecs package SHALL emit valid SARIF 2.1.0 log JSON containing `$schema`, `version: "2.1.0"`, tool driver rules from `CodeRegistry`, results with mapped `level` (`error`, `warning`, `note`), `physicalLocation` and `logicalLocations`, `relatedLocations`, `suppressions`, `fixes` derived from `TextEdit` suggestions, and custom `properties` for `data` and `Danger` distinction.

#### Scenario: Emit SARIF 2.1.0 with rules, physical and logical locations, suppressions, and fixes

- **WHEN** a caller emits a SARIF 2.1.0 log from `ToolInfo`, `CodeRegistry`, and a `DiagnosticBag` containing a suppressed `Danger` diagnostic with a `TextEdit` fix and a non-source `Logical` diagnostic
- **THEN** the output JSON conforms to SARIF 2.1.0 structure with matching `ruleId`, `runs[0].tool.driver.rules`, `suppressions[]`, `fixes[]`, `physicalLocation`, and `logicalLocations[]`
