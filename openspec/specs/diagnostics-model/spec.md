# diagnostics-model Specification

## Purpose

Defines checked source coordinates, lossless source and non-source locations, core diagnostic values, hierarchical codes, five-level severities, orthogonal suppression, code registries, bounded bags, and policy evaluation for shared ecosystem diagnostics.

## Requirements

### Requirement: Checked unit-tagged source coordinates

The diagnostics span model SHALL represent source identifiers, source origins, byte offsets, UTF-16 offsets, byte lengths, 1-based line numbers, 1-based column numbers with explicit column units (`Utf16`, `Scalar`, `Utf8Byte`), and ordered spans through checked types with private fields that reject invalid values with typed errors.

#### Scenario: Reject invalid coordinate boundaries

- **WHEN** a caller constructs a `SourceId` from an empty string or a string containing NUL, a `ByteOffset` or `Utf16Offset` below `0`, a `Line` or `Column` below `1`, or a span whose end precedes its start
- **THEN** construction fails with a typed coordinate error naming the violated rule without panicking

#### Scenario: Preserve explicit column units

- **WHEN** a consumer constructs line-column ranges with `ColumnUnit::Utf16`, `ColumnUnit::Scalar`, and `ColumnUnit::Utf8Byte`
- **THEN** each range retains its declared column unit so UTF-16, Unicode scalar, and UTF-8 byte columns cannot be confused silently

### Requirement: Pure source text indexing and coordinate conversion

`SourceText` SHALL index an immutable text buffer into lines supporting LF, CRLF, and CR line endings, convert between UTF-8 byte offsets, UTF-16 code unit offsets, and 1-based `(Line, Column)` coordinates in any `ColumnUnit`, clamp end-of-file offsets safely, and compute pure Unicode display widths without I/O.

#### Scenario: Convert multi-byte and non-BMP characters accurately

- **WHEN** `SourceText` converts offsets on a line containing ASCII, CJK wide characters, combining marks, and a non-BMP emoji (4 UTF-8 bytes, 2 UTF-16 code units, 1 Unicode scalar)
- **THEN** UTF-8 byte, UTF-16, and Unicode scalar columns match exact code point boundaries and display width reflects wide and zero-width characters

#### Scenario: Clamp end-of-file spans safely

- **WHEN** a parser emits a zero-width span at the end of a file with or without a trailing newline
- **THEN** `SourceText` maps the offset to a valid 1-based line and column without out-of-bounds errors

### Requirement: Lossless source and non-source locations

The diagnostics location model SHALL represent source locations (with byte span, UTF-16 span, line-column range, line-only, or whole-source precision), document paths with occurrence and physical-position steps, logical paths with a checked scheme and optional source backing, 0-based sequence or transcript entries with optional peer role, source backing, and nested payload location, and composite primary-with-context locations.

#### Scenario: Project document paths to RFC 6901 JSON Pointer

- **WHEN** a consumer builds a `DocumentPath` containing `Field` (with duplicate occurrence index), `Index`, `MapKey`, `FieldPosition`, or `FieldNamePosition` steps and a completeness flag
- **THEN** the location retains all physical and occurrence details and projects a deterministic RFC 6901 JSON Pointer with `~` and `/` escaping

#### Scenario: Represent transcript entry findings with nested payload locations

- **WHEN** a protocol validator builds an `Entry` location with 0-based index, optional sender `PeerName`, optional transcript `SourceLocation`, and a nested `DocumentPath` payload location
- **THEN** every field is preserved losslessly for rendering and serialization

#### Scenario: Represent logical IR and AST paths with optional source

- **WHEN** a compiler or printer builds a `Logical` location with a non-empty scheme, non-empty path segments, and optional `SourceLocation`
- **THEN** the location preserves both the logical address and any source span without fabricating coordinates when no source exists

### Requirement: Checked diagnostic codes with hierarchical matching

A diagnostic `Code` SHALL be constructed through a smart constructor that enforces non-empty valid identifier syntax supporting both hyphen-prefixed codes and dot-hierarchical codes, and SHALL support deterministic prefix and wildcard namespace matching.

#### Scenario: Parse ecosystem code formats

- **WHEN** a caller parses `SM-SCAN-001`, `KR-PARSE-012`, `GL-PARSE-001`, `morphir.naming.collision`, and `EmitEachSelector.Unused`
- **THEN** each parses into a valid `Code` value, while empty strings, whitespace, leading or trailing separators, or consecutive separators fail with a typed error

#### Scenario: Match hierarchical prefixes and wildcards

- **WHEN** a suppression rule targets `EmitEachSelector`, `EmitEachSelector.*`, or `morphir.naming.*`
- **THEN** matching accepts exact and descendant codes under that namespace and rejects sibling codes that only share a character prefix

### Requirement: Five-level severity with orthogonal suppression

`Severity` SHALL define five ordered levels (`Error`, `Danger`, `Warning`, `Info`, `Hint`), and suppression state SHALL be stored as an orthogonal optional `Suppression` value on `Diagnostic` so the original severity is never overwritten.

#### Scenario: Preserve original severity on suppressed diagnostics

- **WHEN** a policy suppresses a `Warning` or `Danger` diagnostic with a reason and rule reference
- **THEN** the diagnostic keeps its original `Severity` and records a `Some(Suppression)` value

### Requirement: Immutable structured diagnostic values

`Diagnostic` SHALL be an immutable value with private fields holding a `Code`, `Severity`, headline title, primary message, optional stage or source name, optional primary `Location`, secondary labels attached to any `Location`, notes, help entries, examples, structured fix `Suggestion` values (with optional `TextEdit` lists or snippets and `Applicability`), optional `Suppression`, and optional `Json` metadata.

#### Scenario: Fluent updates do not mutate earlier values

- **WHEN** a caller adds a secondary label, note, help text, example, fix suggestion, or `Json` detail payload to an existing `Diagnostic`
- **THEN** the call returns a new `Diagnostic` containing the addition and leaves the original `Diagnostic` unchanged

### Requirement: Code registry and bounded completeness-tracking bag

`CodeRegistry` SHALL store immutable metadata for registered codes (default severity, title, optional documentation URI, and deprecation state), and `DiagnosticBag` SHALL accumulate diagnostics with an optional positive count limit while tracking dropped count, completeness, error presence, and severity counts.

#### Scenario: Enforce bag limit and record truncation

- **WHEN** a `DiagnosticBag` with a limit of `3` receives `5` diagnostics
- **THEN** it retains the first `3` diagnostics, records `dropped_count == 2`, reports `complete == false`, and preserves accurate error presence tracking

### Requirement: Pure suppression and severity-override policy

`SuppressionPolicy` SHALL evaluate suppression rules and severity overrides deterministically over diagnostics and an optional `CodeRegistry`, enforcing upgrade-only overrides by default and emitting diagnostics for unknown suppression or override codes when a registry is provided.

#### Scenario: Enforce upgrade-only severity overrides

- **WHEN** a policy configures an override from `Warning` to `Error` and another override attempting to downgrade `Error` to `Warning` under default upgrade-only rules
- **THEN** the upgrade applies to matching diagnostics and the downgrade is rejected with a typed policy error

#### Scenario: Report unknown codes in suppression configuration

- **WHEN** a policy contains a suppression or override code not registered in the supplied `CodeRegistry`
- **THEN** policy validation emits a structured diagnostic naming the unknown code instead of ignoring it silently
