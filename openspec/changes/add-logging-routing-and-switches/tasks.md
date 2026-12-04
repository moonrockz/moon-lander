# Tasks: Add logging category routing and dynamic level switches

Status: proposed. Beads epic and story IDs will be assigned after maintainer
approval. Each task group includes its own tests and runnable documentation.

## 1. Tracer bullet: category-aware `enabled_for`, `LevelFilter`, and `FilterRules`

Bead: pending approval

- [x] 1.1 Add defaulted `enabled_for(Self, String?, Level) -> Bool = _` to `Logger` in `pkgs/logging`, implement `enabled_for` on `NullLogger`, `MinLevel`, `FanOut`, and `WithCategory`, and update `WithCategory::log` so the innermost category wins; verify existing `pkgs/logging` and `tests/logging-acceptance` suites pass on `wasm`, `wasm-gc`, `js`, and `native` and confirm a 1-method custom logger compiles unchanged.
- [x] 1.2 Add `LevelFilter` (`AtLeast(Level)` | `Off`), `CategoryPrefix` with smart constructor and typed `FilterError`, immutable `FilterRules` with dot-segment longest-prefix resolution, and `filter_rules` combinator in `pkgs/logging`; verify boundary tests for every `CategoryPrefix` rule, segment-boundary matching, `Off` muting, and pre-parse short-circuiting on all four targets.
- [x] 1.3 Add runnable examples in `pkgs/logging/README.mbt.md` showing `LevelFilter`, `FilterRules`, and `with_category` routing, and verify `moon test` and `mise run lint` pass with updated `pkgs/logging/pkg.generated.mbti`.

## 2. Dynamic `LevelSwitch` and `FilterSwitch`

Bead: pending approval

- [x] 2.1 Add `LevelSwitch` and `FilterSwitch` with `min_level_switch` and `filter_switch` combinators in `pkgs/logging`; verify live threshold changes, `Off` toggling, and live rule swaps for already-created `with_category` loggers on `wasm`, `wasm-gc`, `js`, and `native`.
- [x] 2.2 Document live switches with runnable examples in `pkgs/logging/README.mbt.md` and verify tests and `pkg.generated.mbti` stay clean across all four targets.

## 3. Session and per-sink category routing and live switching

Bead: pending approval

- [x] 3.1 Add optional `FilterRules` and `FilterSwitch` support to `SessionSettings`, `ConsoleSink`, and `FileSink` in `pkgs/logging-hosting-async` with explicit inherit/minimum/rules precedence; verify portable settings tests on `wasm`, `wasm-gc`, `js`, and `native` and confirm existing `minimum=` call sites keep identical behavior.
- [x] 3.2 Update `SessionLogger` and `Core` in `pkgs/logging-hosting-async/runtime` to implement `enabled_for` and evaluate per-sink effective filters (including live `FilterSwitch` updates) at admission; verify native and Node/Bun tests covering per-sink routing, pre-parse short-circuiting, and live switch updates without reopening files.
- [x] 3.3 Update `pkgs/logging-hosting-async/README.mbt.md` and `tests/logging-sinks-acceptance` with runnable examples and acceptance tests, and verify `mise run format`, `mise run check`, and `mise exec -- openspec validate --all --strict`.

## Workflow follow-up

- Create a beads epic and one story per group after maintainer approval and fill in the `Bead:` lines.
- The last group's pull request archives `add-logging-routing-and-switches`, updates `openspec/specs/`, and closes the beads and epic after merge per `CONTRIBUTING.md`.
