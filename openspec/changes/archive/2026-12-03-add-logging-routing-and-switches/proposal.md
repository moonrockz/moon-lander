# Proposal: Add logging category routing and dynamic level switches

## Why

Applications can currently filter log events only by a static minimum level on a
logger wrapper or on a sink. They cannot set different thresholds for different
categories (for example `Debug` for `morphir.build` and `Warning` for `http`),
silence a noisy category without disabling a whole sink, or raise and lower log
verbosity while a process runs. Without category-aware level checks and live
switches, callers either drop useful diagnostics or pay template parsing costs
for disabled categories.

## What Changes

- Add a defaulted `enabled_for(Self, String?, Level) -> Bool = _` method on the
  open `Logger` trait in `moonrockz/moon-lander-logging`. Existing `Logger`
  implementations continue to compile without changes because the default
  delegates to `enabled(self, level)`.
- Update `with_category` so it checks `enabled_for` with its category before
  building events, and so the innermost (call-site) `with_category` wrapper
  keeps its category instead of being overwritten by outer wrappers.
- Add pure, immutable domain types in `moonrockz/moon-lander-logging`:
  - `LevelFilter` (`AtLeast(Level)` or `Off`) so rules and switches can disable
    a category or sink without adding an unemit-able level to `Level`.
  - `CategoryPrefix` with a smart constructor and typed `FilterError` for
    dot-separated category prefixes.
  - `FilterRules` holding a default `LevelFilter` and prefix overrides resolved
    by longest dot-segment prefix match.
- Add live switch handles in `moonrockz/moon-lander-logging`:
  - `LevelSwitch` holding a mutable `LevelFilter` read synchronously during
    level checks.
  - `FilterSwitch` holding a mutable `FilterRules` snapshot swapped atomically
    within the single runtime.
- Add pure combinators (`min_level_switch`, `filter_rules`, `filter_switch`) so
  any `&Logger` can route by category and switch verbosity at runtime.
- Extend `moonrockz/moon-lander-logging-hosting-async` (`SessionSettings`,
  `ConsoleSink`, `FileSink`, and `Session`) additively so a session accepts
  default `FilterRules` or a `FilterSwitch`, and each sink can specify optional
  per-sink `FilterRules` or `LevelFilter` overrides while keeping existing
  `minimum=` parameters unchanged.

## Capabilities

### New Capabilities

None. Category routing and dynamic switches extend the existing `logging` and
`logging-sinks` capabilities.

### Modified Capabilities

- `logging`: Add defaulted `enabled_for` on `Logger`, fix nested `with_category`
  precedence and category-aware pre-parse checks, and add `LevelFilter`,
  `CategoryPrefix`, `FilterRules`, `LevelSwitch`, `FilterSwitch`, and their
  combinators.
- `logging-sinks`: Add session-default and per-sink `FilterRules` / live switch
  support on `SessionSettings`, `ConsoleSink`, `FileSink`, and `SessionLogger`.

## Tracking

Beads epic and story IDs will be created after maintainer approval, one story
per task group in `tasks.md`. This change is Change 1 of a coordinated
three-change logging roadmap, followed by `add-logging-context-enrichment`
(Change 2) and `add-logging-config-binding` (Change 3).

## Impact

- `pkgs/logging`: Additive trait method with default, domain types, switch
  handles, and combinators. Keeps core-only dependencies and identical API and
  behavior across `wasm`, `wasm-gc`, `js`, and `native`.
- `pkgs/logging-hosting-async`: Additive filter fields and optional parameters on
  `SessionSettings`, `ConsoleSink`, `FileSink`, and `Session` runtime. Keeps
  existing `minimum=` constructors compatible and imports no config or hosting
  module.
- `tests/logging-acceptance` and `tests/logging-sinks-acceptance`: New tests for
  prefix matching, `Off` filtering, live switching, innermost category
  precedence, and per-sink routing.
- Generated `pkg.generated.mbti` updates for `pkgs/logging` and
  `pkgs/logging-hosting-async`.

## Out of scope

- Explicit context properties and structured scopes (covered by
  `add-logging-context-enrichment`).
- Configuration file, environment variable, and CLI binding for rules and sinks
  (covered by `add-logging-config-binding`).
- Cross-thread lock-free synchronization for switches (sessions and loggers
  remain single-runtime values).
- Glob or regular-expression category patterns (only dot-segmented prefixes are
  supported).
- Adding an `Off` or `None` case to the `Level` enum.
