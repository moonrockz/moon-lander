# Proposal: Add explicit logging context enrichment

## Why

Applications need to attach shared diagnostic fields—such as request IDs,
tenant names, workspace paths, or build targets—to every event emitted within
an operation without repeating those fields in every log call. Today,
`moonrockz/moon-lander-logging` only supports attaching a category name via
`with_category`, and `LogEvent` holds only template-bound properties. Adding
explicit context enrichment lets libraries and hosts carry structured context
across synchronous and async calls while keeping message template rendering
predictable.

## What Changes

- Extend `LogEvent` in `moonrockz/moon-lander-logging` with immutable context
  properties (`context() -> Array[(String, Json)]` and
  `all_properties() -> Array[(String, Json)]`), stored separately from
  template-bound properties so enriched values never hijack or fill template
  holes in `message()` or `segments()`.
- Add explicit logger enrichment combinators in `moonrockz/moon-lander-logging`:
  - `with_property(&Logger, String, Json) -> &Logger`
  - `with_properties(&Logger, Array[(String, Json)]) -> &Logger`
  - `scoped(&Logger, Array[(String, Json)], (&Logger) -> T raise) -> T raise`
    (or non-raising closure helper) for scoped lexical enrichment.
  Context flows outer-to-inner and is deep-copied on wrap and read so callers
  cannot mutate retained events or enrichers.
- Update `LogRecord` and pure formatters in `moonrockz/moon-lander-logging/formatting`:
  - Capture context properties on `LogRecord` (`context()`, `all_properties()`).
  - Emit context properties (outer-to-inner) before template-bound properties in
    `format_json_line` (schema version 1) and `format_json_object_line` (schema
    version 2), so in `NamedObject` mode event properties win over inner context
    properties, which win over outer context properties, and repeated names keep
    full history in `duplicateProperties` without bumping the schema version.
  - Add opt-in context rendering for `format_console` and `format_text`
    (disabled by default so existing output stays unchanged), with full control
    character escaping and `Literate` theme styling.
- Add an opt-in `include_context : Bool` setting (default `false`) on
  `ConsoleSink` and `FileSink` (for `Text` files) in
  `moonrockz/moon-lander-logging-hosting-async`.

## Capabilities

### New Capabilities

None. Context enrichment extends the existing `logging`, `logging-sinks`, and
`object-json-properties` capabilities.

### Modified Capabilities

- `logging`: Add immutable context properties on `LogEvent` isolated from
  template hole rendering, plus explicit `with_property`, `with_properties`,
  and `scoped` enrichment combinators.
- `logging-sinks`: Capture and emit context properties in JSON Lines sinks and
  add opt-in `include_context` rendering for console and readable text file
  sinks.
- `object-json-properties`: Define precedence and duplicate history ordering
  between outer context, inner context, and event template properties in schema
  version 2 `NamedObject` output.

## Tracking

Beads epic and story IDs will be created after maintainer approval, one story
per task group in `tasks.md`. This change is Change 2 of the coordinated
three-change logging roadmap, after `add-logging-routing-and-switches` (Change 1)
and before `add-logging-config-binding` (Change 3).

## Impact

- `pkgs/logging`: Additive context storage on `LogEvent` and pure combinators.
  Keeps core-only dependencies and identical API across `wasm`, `wasm-gc`,
  `js`, and `native`.
- `pkgs/logging/formatting`: Additive `LogRecord` accessors and opt-in console
  and text context formatting, plus context inclusion in JSONL v1 and v2.
- `pkgs/logging-hosting-async`: Additive `include_context` option (default
  `false`) on `ConsoleSink` and `FileSink`.
- `tests/logging-acceptance` and `tests/logging-sinks-acceptance`: Tests for
  isolation from template holes, defensive copying, precedence ordering, JSONL
  v1/v2 decoding, and opt-in console/text rendering.
- Generated `pkg.generated.mbti` updates for `pkgs/logging`,
  `pkgs/logging/formatting`, and `pkgs/logging-hosting-async`.

## Out of scope

- Ambient async-local or thread-local `BeginScope` stacks (MoonBit has no
  built-in `AsyncLocal`; enrichment is explicit logger derivation).
- Named/templated breadcrumb scope frames (for example `=> Request GET /ir`).
- Schema version 3 or a separate top-level `"scopes"` JSON Lines field.
- Configuration binding for `include_context` (covered by
  `add-logging-config-binding`).
