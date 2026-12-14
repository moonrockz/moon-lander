# Proposal

## Why

Ecosystem projects (`moonrockz/smithy`, `moonrockz/krueger`, `moonrockz/gleam-parser`, `moonrockz/moonspec`, and `finos/morphir-moonbit`) each define separate diagnostic types, span converters, suppression rules, and terminal or JSON renderers. None of the five repositories emits SARIF 2.1.0, and each duplicates Unicode display-width alignment, UTF-8/UTF-16 line-column math, and LSP conversion. Providing one zero-dependency diagnostics module in Moon-Lander gives every compiler, parser, validator, and protocol tool a shared representation without pulling in configuration parsers, format codecs, or async runtimes.

## What Changes

- Add a standalone framework module `moonrockz/moon-lander-diagnostics` in `pkgs/diagnostics/` with zero third-party or sibling framework dependencies (`moonbitlang/core` only), building and testing on `wasm`, `wasm-gc`, `js`, and `native`.
- Organize `pkgs/diagnostics/` as an acyclic five-package graph:
  - `moonrockz/moon-lander-diagnostics/span`: Checked unit-tagged source coordinates (`SourceId`, `SourceOrigin`, `ByteOffset`, `Utf16Offset`, `Line`, `Column`, `ColumnUnit`, `ByteSpan`, `Utf16Span`, `LineColRange`), indexed `SourceText` line tables and exact conversions, pure `SourceProvider` lookup, and Unicode display-width calculation.
  - `moonrockz/moon-lander-diagnostics/location`: Lossless `Location` model covering source spans (`Source`), document paths with occurrence and physical-position steps plus RFC 6901 projection (`DocumentPath`), logical addresses (`Logical`), transcript or sequence entries (`Entry`), and nested context pairs (`Composite`).
  - `moonrockz/moon-lander-diagnostics` (root): Checked diagnostic `Code` with hierarchical prefix matching, five-level `Severity` (`Error`, `Danger`, `Warning`, `Info`, `Hint`) with orthogonal `Suppression`, immutable `Diagnostic` with labels, notes, help, examples, structured fix `Suggestion` / `TextEdit`, and `data: Json?`, `CodeRegistry`, bounded completeness-tracking `DiagnosticBag`, and pure `SuppressionPolicy` (hierarchical suppressions, upgrade-only severity overrides, and unknown-code diagnostics).
  - `moonrockz/moon-lander-diagnostics/render`: Pure `&Logger` / `String` short single-line renderer, multi-file codespan terminal renderer (Unicode widths, tab stops, multi-line gutter lanes, overlapping/hanging labels, EOF clamping, per-line ANSI painting), and structured styled-block projection (`Block` / `StyledChunk`) with zero I/O.
  - `moonrockz/moon-lander-diagnostics/json`: Versioned lossless canonical JSON and JSONL round-trip codecs, bidirectional LSP 3.17 / MEP mapping, and SARIF 2.1.0 log emission.
- Register `pkgs/diagnostics` in `moon.work`, workspace package and version validation, the publication allowlist, candidate and published registry consumer checks, and a zero-test-checked `check:diagnostics` task across all four targets.

## Capabilities

### New Capabilities

- `diagnostics-model`: Checked source coordinates, lossless source and non-source locations, core diagnostic values, hierarchical codes, five-level severities, orthogonal suppression, code registry, bounded bags, and suppression and severity-override policy evaluation.
- `diagnostics-rendering`: Pure short single-line rendering, multi-file codespan terminal rendering with Unicode display widths and explicit color control, and structured styled-block projection without I/O.
- `diagnostics-codecs`: Versioned lossless canonical JSON and JSONL codecs, bidirectional LSP 3.17 / MEP diagnostic conversion, and SARIF 2.1.0 emission.

### Modified Capabilities

- `framework-modules`: Expand the framework module set from thirteen to fourteen modules by adding `moonrockz/moon-lander-diagnostics` in `pkgs/diagnostics` with zero third-party or framework dependencies and shared workspace version alignment.
- `framework-publication`: Expand the publication allowlist from seventeen to eighteen library modules by adding `moonrockz/moon-lander-diagnostics` and isolated four-target candidate and published registry consumer verification.

## Tracking

Tracked by `lander-hkw` (`lander-hkw.1`, `lander-hkw.2`, `lander-hkw.3`, `lander-hkw.4`, `lander-hkw.5`).

## Impact

- Adds `pkgs/diagnostics/` (`moon.mod` and five packages) and four-target acceptance and property test suites under `tests/diagnostics-acceptance/` and `tests/diagnostics-laws/`.
- Updates `moon.work`, `scripts/validate-packages.mbtx`, `scripts/publish.mbtx`, `scripts/check-framework-registry.mbtx`, `scripts/check.mbtx`, `.config/mise/tasks/check/diagnostics`, and `scripts/check-diagnostics.mbtx`.
- Keeps `moonrockz/moon-lander` (the umbrella module) unchanged unless the maintainer decides to re-export diagnostics there.
- **Out of scope:** Filesystem or terminal I/O inside `moonrockz/moon-lander-diagnostics` (callers read files and inspect `NO_COLOR` or TTY state in their host shell), interactive terminal or web UI components, consumer migrations inside `smithy`, `krueger`, `gleam-parser`, `moonspec`, or `morphir-moonbit`, and format-specific codecs owned by individual consumers (Cucumber Messages NDJSON, JUnit XML, Ion binary encoding).
