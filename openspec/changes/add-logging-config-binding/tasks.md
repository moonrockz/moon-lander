# Tasks: Add config-driven logging binding and host startup

Status: proposed. Beads epic and story IDs will be assigned after maintainer
approval. Implement after `add-logging-routing-and-switches` (Change 1) and
`add-logging-context-enrichment` (Change 2). Each task group includes its own
tests and runnable documentation.

## 1. Tracer bullet: portable `hosting/logging/config` binder

Bead: pending approval

- [ ] 1.1 Create `pkgs/hosting/logging/config` with portable imports only (`core`, `config`, `logging`, `logging/formatting`, `logging/rolling`, and portable `logging-hosting-async`) and implement `bind_filter_rules` and `bind_session_settings` for `level`, `include_context`, `categories`, and `console` with absent-section defaults and strict unknown-key rejection; verify compilation and unit tests on `wasm`, `wasm-gc`, `js`, and `native` plus `mise run validate`.
- [ ] 1.2 Implement named `[logging.files.<name>]` binding (relative path resolution against explicit `base_dir`, optional `stem` defaulting to `<name>`, format, `json_properties`, rolling policy, `max_bytes`, `retain_files`, per-sink filters, `include_context`, `enabled = false` skipping, and duplicate file-set rejection) plus `[logging.queue]` (`max_events`, `max_bytes`, `max_record_bytes`, `drain_limit` via `TimeLimit`); verify layered merge, env override, Windows/POSIX path resolution, and exact `ConfigError` `Blame` diagnostics across all four targets.
- [ ] 1.3 Add `pkgs/hosting/logging/config/README.mbt.md` with runnable examples covering layered TOML/env overlays and CLI mapping, and verify `moon test`, `mise run lint`, and `pkg.generated.mbti` across all four targets.

## 2. Post-config host lifecycle seam and `run_configured` bridge

Bead: pending approval

- [ ] 2.1 Introduce the internal two-phase host preparation seam in `pkgs/hosting` (argument parsing and config loading separated cleanly from services factory and engine execution) so a wrapper can start a `Session` after `Config` loads and still keep failure reporting, signals, timeouts, and exit-code precedence intact; verify all existing `pkgs/hosting` and `tests/console-host-scenarios` suites pass unchanged on native and JS.
- [ ] 2.2 Add `run_configured` and `run_configured_with_session` to `pkgs/hosting/logging` using `bind_session_settings` with `content_root` as default `base_dir`, wiring default failure reporting, unconditional bounded drain, sink-failure stderr reporting, `SignalProbe`, and `completed`; verify native and Node/Bun tests covering `--help` side-effect freedom, invalid config reporting, CLI `--log-level` override, rolling file output, first-signal drain, and early hosted close.
- [ ] 2.3 Update `pkgs/hosting/logging/README.mbt.md` and `tests/logging-sinks-acceptance` with runnable end-to-end config-driven host examples, and verify `mise run format`, `mise run check`, and `mise exec -- openspec validate --all --strict`.

## Workflow follow-up

- Create a beads epic and one story per group after maintainer approval and fill in the `Bead:` lines.
- The last group's pull request archives `add-logging-config-binding`, updates `openspec/specs/`, and closes the beads and epic after merge per `CONTRIBUTING.md`.
