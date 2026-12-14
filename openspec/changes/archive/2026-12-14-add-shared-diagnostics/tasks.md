# Tasks

## 1. Module scaffold, workspace wiring, and checked source spans (tracer bullet)

Bead: lander-hkw.1

- [x] 1.1 Create `pkgs/diagnostics/moon.mod` (`moonrockz/moon-lander-diagnostics`, zero third-party or framework dependencies, aligned with root version) and register `./pkgs/diagnostics` in `moon.work`, `scripts/validate-packages.mbtx`, `scripts/publish.mbtx`, and `scripts/check-framework-registry.mbtx`; verify with `mise run validate`.
- [x] 1.2 Add `scripts/check-diagnostics.mbtx` and `.config/mise/tasks/check/diagnostics` (failing on zero-test legs across `wasm`, `wasm-gc`, `js`, and `native`) and wire `check:diagnostics` into `scripts/check.mbtx`; verify script self-tests with `mise run test:scripts`.
- [x] 1.3 Implement `pkgs/diagnostics/span/` (`SourceId`, `SourceOrigin`, `ByteOffset`, `Utf16Offset`, `ByteLength`, `Line`, `Column`, `ColumnUnit`, `ByteSpan`, `Utf16Span`, `LineColRange`, `SourceText`, `SourceProvider`, `SourceMap`, and pure Unicode display width) and verify smart-constructor boundary rules, LF/CRLF/CR indexing, non-BMP UTF-8/UTF-16/scalar conversions, EOF clamping, and width tables on all four targets.
- [x] 1.4 Add property tests for coordinate conversions in `tests/diagnostics-laws/`, document `pkgs/diagnostics/span/README.mbt.md`, commit generated `.mbti` interfaces, and verify with `mise run check:diagnostics`.

## 2. Lossless source and non-source locations

Bead: lander-hkw.2

- [x] 2.1 Implement `pkgs/diagnostics/location/` (`SpanRef`, `SourceLocation`, `PathStep`, `DocumentLocation` with RFC 6901 JSON Pointer projection and `complete` flag, `LogicalLocation` with checked `LocationScheme`, `EntryLocation` with checked 0-based `EntryIndex`, `PeerName`, and nested `Location`, and `Location::Composite`) and verify every constructor rule and invalid-input error on all four targets.
- [x] 2.2 Add unit tests and RFC 6901 escaping/round-trip property tests in `tests/diagnostics-laws/`, document `pkgs/diagnostics/location/README.mbt.md`, update `.mbti` interfaces, and verify with `mise run check:diagnostics`.

## 3. Core diagnostics, code registry, bounded bag, and suppression policy

Bead: lander-hkw.3

- [x] 3.1 Implement root package `pkgs/diagnostics/` core types (`Code` with hyphen and dot syntax and hierarchical prefix matching, `SuppressionRule` with wildcards, `Severity` with `Error | Danger | Warning | Info | Hint`, orthogonal `Suppression`, `Stage`, `Label`, `Suggestion` / `TextEdit` / `Applicability`, and immutable `Diagnostic` with `data: Json?`) and verify immutability and every boundary rule on all four targets.
- [x] 3.2 Implement `CodeRegistry`, bounded completeness-tracking `DiagnosticBag` (count limits, dropped counts, severity counts, deterministic sorting, optional dedup), and pure `SuppressionPolicy` (hierarchical suppressions, default upgrade-only severity overrides, and unknown-code diagnostics when checked against `CodeRegistry`); verify with unit tests and four-target acceptance scenarios in `tests/diagnostics-acceptance/`.
- [x] 3.3 Document `pkgs/diagnostics/README.mbt.md`, update `.mbti` interfaces, and verify with `mise run check:diagnostics`.

## 4. Pure short, codespan, and styled-block renderers

Bead: lander-hkw.4

- [x] 4.1 Implement `pkgs/diagnostics/render/` (`RenderConfig`, `ColorMode`, checked `TabWidth`, `render_short`, and `render_codespan` supporting multi-file grouping, dynamic gutters, multi-line lanes, overlapping/hanging labels, EOF clamping, tab stops, Unicode display widths, missing-source fallback, and per-line ANSI resets) and verify golden snapshots and `ColorMode::Never` zero-escape guarantees across all four targets.
- [x] 4.2 Implement structured styled-block projection (`Block`, `StyledChunk`, `Style`, `to_blocks`, `render_blocks`) and verify Elm-style structured rendering and four-target acceptance scenarios in `tests/diagnostics-acceptance/`.
- [x] 4.3 Document terminal and styled-block examples in `pkgs/diagnostics/render/README.mbt.md`, update `.mbti` interfaces, and verify with `mise run check:diagnostics`.

## 5. Canonical JSON/JSONL, LSP 3.17 / MEP, and SARIF 2.1.0 codecs and publication gate

Bead: lander-hkw.5

- [x] 5.1 Implement `pkgs/diagnostics/json/` canonical JSON (`schema_version: 1`) and JSONL encode/decode codecs with typed `CodecError` reporting and verify lossless round-trip laws for every `Location`, `Severity`, `Suppression`, `Suggestion`, and `data` variant in `tests/diagnostics-laws/` across all four targets.
- [x] 5.2 Implement bidirectional LSP 3.17 / MEP conversion (0-based `(line, utf16 character)` positions, severity mapping, `relatedInformation`, and lossless MEP `data` preservation) and verify non-BMP UTF-16 ranges and round-trip preservation on all four targets.
- [x] 5.3 Implement SARIF 2.1.0 log emission (`ToolInfo`, `CodeRegistry` rules, `physicalLocation`, `logicalLocations`, `relatedLocations`, `suppressions`, `fixes`, and `properties`) and verify SARIF 2.1.0 structure in `tests/diagnostics-acceptance/`.
- [x] 5.4 Document terminal, JSON/JSONL, LSP, and SARIF examples covering `smithy`, `krueger`, `gleam-parser`, `moonspec`, and `morphir-moonbit` patterns in `pkgs/diagnostics/json/README.mbt.md`, commit generated `.mbti` interfaces, and pass the full strict gate (`mise run format`, `mise run check`, and isolated candidate archive verification via `mise run check:framework-registry`).

## Workflow follow-up

- Create the five child story beads under `lander-hkw` after maintainer approval and record each ID on the `Bead:` lines above.
- Archive `add-shared-diagnostics` in the pull request that lands the final story, close the child beads and `lander-hkw` with PR and merge SHA, and sync Dolt.
