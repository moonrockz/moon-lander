# Proposal: Add config-driven logging binding and host startup

## Why

Applications using Moon-Lander's configuration and hosting modules must
currently construct `SessionSettings`, `ConsoleSink`, `FileSink`, and filter
rules in MoonBit code before the host loads configuration. As a result, users
cannot tune log levels, per-category filters, console colors, or rolling file
destinations from configuration files, profiles, environment variables, or CLI
overrides like `--log-level`. Adding a portable configuration binder and a
post-config host startup path lets applications configure logging declaratively
without breaking the module dependency boundary that keeps
`moonrockz/moon-lander-logging-hosting-async` independent of `config` and
`hosting`.

## What Changes

- Add a portable `moonrockz/moon-lander-hosting/logging/config` package (all
  four targets: `wasm`, `wasm-gc`, `js`, and `native`) that binds a `Config`
  section (default key `"logging"`) into `SessionSettings` and `FilterRules`
  using `FromConfig` / `ConfigNode` decoding with full `Blame` and
  `BindFailure` provenance:
  - Binds default `level` (`LevelFilter`), `include_context`, and
    `[logging.categories]` (`FilterRules`).
  - Binds `[logging.console]` (`enabled`, `stream`, `level`, `categories`,
    `color`, `theme`, `include_context`).
  - Binds named `[logging.files.<name>]` tables so layered files, profiles, and
    environment variables merge field-by-field and can disable individual sinks
    with `enabled = false`, resolving relative `directory` paths against an
    explicit `base_dir : AbsolutePath`.
  - Binds `[logging.queue]` (`max_events`, `max_bytes`, `max_record_bytes`, and
    `drain_limit` reusing `TimeLimit`).
  - Rejects unknown keys and domain-rule violations (`SettingsError`,
    `RollingError`, `FilterError`) as `ConfigError` values pointing to the exact
    config path and source origin.
- Add post-config console host entry points in
  `moonrockz/moon-lander-hosting/logging` (`native` and `js`) that parse CLI
  arguments (`--help`/`--version` stay side-effect-free), load `Config`, bind
  `SessionSettings` with `content_root` as the default `base_dir`, start the
  `Session` before calling the services factory, and preserve unconditional
  bounded drain, failure reporting, exit-code precedence, `SignalProbe`
  ownership, and `completed` reporting.
- Keep existing `hosting/logging::run` and `run_with_session` unchanged, and
  keep `moonrockz/moon-lander-logging-hosting-async` free of any `config` or
  `hosting` dependency.

## Capabilities

### New Capabilities

- `logging-configuration`: Portable declarative binding from `Config` to
  `FilterRules`, `ConsoleSink`, named `FileSink` entries, queue/drain limits,
  and `SessionSettings` with explicit base-directory resolution and config
  provenance.

### Modified Capabilities

- `logging-sinks`: Add post-config console host startup in `hosting/logging`
  that binds logging settings from loaded `Config` before starting the session
  and services.

## Tracking

Beads epic and story IDs will be created after maintainer approval, one story
per task group in `tasks.md`. This change is Change 3 of the coordinated
three-change logging roadmap, building on `add-logging-routing-and-switches`
(Change 1) and `add-logging-context-enrichment` (Change 2).

## Impact

- `pkgs/hosting/logging/config`: New portable package inside
  `moonrockz/moon-lander-hosting` (no new framework module; reuses existing
  `hosting` imports of `core`, `logging`, `config`, and `logging-hosting-async`).
- `pkgs/hosting` and `pkgs/hosting/logging`: Internal lifecycle seam allowing
  the logging bridge to start the bound `Session` after `Config` loads and
  before the services factory runs, plus public `run_configured` /
  `run_configured_with_session` entry points.
- `tests/hosting-config-acceptance` and `tests/logging-sinks-acceptance` (or a
  dedicated acceptance suite): Pure 4-target binding tests and native/Node/Bun
  end-to-end host tests including CLI `--log-level` override, profile/env
  overlay, `--help` side-effect freedom, and invalid config error reporting.
- Generated `pkg.generated.mbti` for `pkgs/hosting/logging/config` (and
  `pkgs/hosting` if internal hooks touch public signatures).

## Out of scope

- Live configuration file watching or automatic hot-reload of `FilterSwitch`
  when config files change on disk (manual `FilterSwitch::set` from Change 1
  remains the live update mechanism).
- Importing `config` or `hosting` from `moonrockz/moon-lander-logging` or
  `moonrockz/moon-lander-logging-hosting-async`.
- Pre-config bootstrap file logging before `Config` is loaded (config load
  failures report directly to stderr through the standard host reporter).
- Custom plugin/third-party sink types in the declarative schema.
