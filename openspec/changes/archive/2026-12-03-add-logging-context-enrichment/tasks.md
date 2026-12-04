# Tasks: Add explicit logging context enrichment

Status: proposed. Beads epic and story IDs will be assigned after maintainer
approval. Implement after `add-logging-routing-and-switches` so enrichment
wrappers forward `enabled_for` cleanly. Each task group includes its own tests
and runnable documentation.

## 1. Tracer bullet: `LogEvent` context storage and enrichment combinators

Bead: pending approval

- [x] 1.1 Add separate immutable `context_props` storage on `LogEvent` with `context()` and `all_properties()` accessors, keeping `properties()`, `property()`, `message()`, and `segments()` strictly isolated from context; verify unit tests on `wasm`, `wasm-gc`, `js`, and `native` prove context never hijacks bound holes or fills missing holes and defensive copies prevent mutation.
- [x] 1.2 Add `with_property`, `with_properties`, and `scoped` combinators in `pkgs/logging` forwarding `enabled` and `enabled_for` unchanged and preserving outer-to-inner context order; verify nested wrapper ordering, input mutation isolation, and zero-allocation short-circuiting when disabled on all four targets.
- [x] 1.3 Add runnable examples in `pkgs/logging/README.mbt.md` showing `with_property`, `with_properties`, and `scoped`, and verify `moon test` and `mise run lint` pass with updated `pkgs/logging/pkg.generated.mbti`.

## 2. Formatting: JSONL v1/v2 precedence and opt-in console/text context

Bead: pending approval

- [x] 2.1 Capture context on `LogRecord` (`context()`, `all_properties()`) and emit context outer-to-inner before template properties in `format_json_line` (v1) and `format_json_object_line` (v2); verify independent JSON parsing tests covering event-over-inner-over-outer precedence, `duplicateProperties` history, metadata isolation, and byte-identical output when context is empty on all four targets.
- [x] 2.2 Add opt-in `include_context` formatting support for console (`Plain` and `Literate`) and readable text layouts with control-character escaping and ANSI reset; verify default output stays unchanged, opt-in output renders escaped context cleanly, and update `pkgs/logging/formatting/README.mbt.md` and `pkg.generated.mbti`.

## 3. Sink integration for opt-in console and text context

Bead: pending approval

- [x] 3.1 Add `include_context~ : Bool = false` to `ConsoleSink` and `FileSink` in `pkgs/logging-hosting-async` and wire it through `pkgs/logging-hosting-async/runtime` formatters; verify portable settings tests on all four targets and native plus Node/Bun sink tests covering console, readable text, and JSONL v1/v2 rolling files with enriched loggers.
- [x] 3.2 Update `pkgs/logging-hosting-async/README.mbt.md` and `tests/logging-sinks-acceptance` with runnable examples and acceptance tests, and verify `mise run format`, `mise run check`, and `mise exec -- openspec validate --all --strict`.

## Workflow follow-up

- Create a beads epic and one story per group after maintainer approval and fill in the `Bead:` lines.
- The last group's pull request archives `add-logging-context-enrichment`, updates `openspec/specs/`, and closes the beads and epic after merge per `CONTRIBUTING.md`.
