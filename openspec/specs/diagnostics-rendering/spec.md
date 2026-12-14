# diagnostics-rendering Specification

## Purpose

Defines pure, I/O-free diagnostic rendering to compact single-line output, multi-file codespan terminal reports with Unicode display-width alignment and explicit color control, and structured styled blocks for custom frontends.

## Requirements

### Requirement: Pure rendering with explicit inputs and zero I/O

All diagnostic renderers SHALL write to `&Logger` or return `String` values over explicit `RenderConfig` and `SourceProvider` inputs without reading files, querying terminal state, or reading environment variables such as `NO_COLOR`.

#### Scenario: Disable ANSI escapes deterministically

- **WHEN** a caller renders diagnostics with `ColorMode::Never`
- **THEN** the rendered output contains zero ANSI escape sequences on all four targets (`wasm`, `wasm-gc`, `js`, `native`)

#### Scenario: Paint ANSI styles per line

- **WHEN** a caller renders a multi-line codespan report with `ColorMode::Always`
- **THEN** each styled line resets ANSI styling before its line break so line-oriented log splitters never bleed color across lines

### Requirement: Compact single-line diagnostic rendering

The short renderer SHALL format each diagnostic into a deterministic single-line summary containing its formatted primary location (source file and coordinates, document path, logical address, or entry index), severity, code, and headline or message, while optionally omitting suppressed diagnostics according to `RenderConfig`.

#### Scenario: Render source and non-source diagnostics in short form

- **WHEN** the short renderer formats one source-span diagnostic and one transcript `Entry` diagnostic with a nested `DocumentPath`
- **THEN** each renders on a single line with its location summary, severity, code, and message

### Requirement: Multi-file codespan terminal rendering

The codespan renderer SHALL format primary and secondary labels grouped across one or more sources with line-number gutters, multi-line gutter lanes, overlapping and hanging label underlines, safe EOF clamping, configurable tab-stop expansion, Unicode display-width alignment, and structured sections for notes, help, examples, and fix suggestions.

#### Scenario: Align underlines across tabs and wide Unicode text

- **WHEN** a source line contains leading tabs, CJK wide characters, and combining marks and a label highlights a slice after them
- **THEN** the underline starts at the exact visual display column under the target slice for the configured `TabWidth`

#### Scenario: Render multi-line, overlapping, and missing-source labels

- **WHEN** a diagnostic has a multi-line primary span, an overlapping secondary span, a label in a second source file, and a label whose source text is absent from `SourceProvider`
- **THEN** the renderer emits gutter lanes for the multi-line span, resolves overlapping labels cleanly, displays the secondary file header, and degrades the missing-source label to a location line without failing

### Requirement: Structured styled-block projection

The rendering package SHALL project any `Diagnostic` into an immutable sequence of typed `Block` values (`Heading`, `Text`, `Excerpt`, `Note`, `Help`, `Example`, `Suggestion`) composed of semantically styled chunks, enabling Elm-style or custom terminal renderers to consume layout structure directly.

#### Scenario: Project diagnostic sections into styled blocks

- **WHEN** a caller projects a diagnostic with an excerpt, note, help message, example, and fix suggestion into `Array[Block]`
- **THEN** the projection preserves each section as its typed `Block` variant with semantic style tags and renders deterministically to plain or colored text
