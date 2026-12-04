# logging-configuration Specification

## Purpose

Bind declarative Moon-Lander configuration sections into typed logging filter
rules and session sink settings with full source provenance, explicit path
resolution, and identical pure behavior across all four targets.

## ADDED Requirements

### Requirement: Portable declarative logging binding
`moonrockz/moon-lander-hosting/logging/config` SHALL compile and test on
`wasm`, `wasm-gc`, `js`, and `native` without performing filesystem or console
I/O. It SHALL bind a configuration section (default key `"logging"`) into typed
`SessionSettings` and `FilterRules` values using `ConfigNode` decoding with
`Blame` provenance. When the section is absent, binding SHALL return valid
standard defaults (`SessionSettings::standard()` or caller-supplied defaults).

#### Scenario: Absent logging section yields standard defaults
- **WHEN** an empty `Config` is bound with default key `"logging"` and an explicit `base_dir`
- **THEN** binding succeeds with the standard stderr console sink at `Information`, no file sinks, and default queue and drain limits

#### Scenario: Binding runs on all four targets without I/O
- **WHEN** the logging configuration test suite runs on `wasm`, `wasm-gc`, `js`, and `native`
- **THEN** every target compiles and passes all binding, error-blame, and path-resolution tests

### Requirement: Declarative level, category, and console schema
The binder SHALL decode default `level` (`LevelFilter`, case-insensitive),
`include_context` (default `false`), and `categories` (map of `CategoryPrefix`
to `LevelFilter`). It SHALL decode `console` (`enabled`, `stream`, `color`,
`theme`, and optional `level`, `categories`, and `include_context`). Setting
`console.enabled = false` SHALL omit the console destination.

#### Scenario: Layered config and CLI overrides compose cleanly
- **WHEN** a base file sets `logging.level = "Information"` and `logging.categories."morphir.build" = "Debug"`, and a higher-priority env or CLI override sets `logging.level = "Warning"`
- **THEN** the bound `SessionSettings` uses default `Warning` while keeping `"morphir.build"` at `Debug`

#### Scenario: Console can be disabled declaratively
- **WHEN** config sets `logging.console.enabled = false`
- **THEN** `settings.console()` is `None`

### Requirement: Named rolling file sinks with explicit base directory
The binder SHALL decode file destinations from a named table `files.<name>` so
layered sources can override one field or set `enabled = false`. Each enabled
sink SHALL decode `directory`, optional `stem` (defaulting to `<name>`),
`format`, `json_properties`, `rolling`, `max_bytes`, `retain_files` (positive
int or `"all"`), and optional `level`, `categories`, and `include_context`.
Relative `directory` paths SHALL resolve against `base_dir : AbsolutePath`.

#### Scenario: Named file sink merges across layers and resolves relative path
- **WHEN** a base config defines `logging.files.main` with `directory = "logs"`, `format = "jsonl"`, `json_properties = "named_object"`, and a production overlay sets `logging.files.main.level = "Warning"`, bound with `base_dir = "/srv/acme"`
- **THEN** the bound `FileSink` writes to `/srv/acme/logs` with stem `main`, `JsonLines`, `NamedObject`, and minimum level `Warning`

#### Scenario: Overlay disables one named file sink
- **WHEN** a base config defines `logging.files.main` and `logging.files.trace`, and an overlay sets `logging.files.trace.enabled = false`
- **THEN** only `main` appears in `settings.files()`

### Requirement: Queue limits and strict validation with blame
The binder SHALL decode `queue` (`max_events`, `max_bytes`, `max_record_bytes`,
and `drain_limit` parsed through `TimeLimit`'s `FromConfig`). It SHALL reject
unknown keys by default and SHALL report every domain failure (`FilterError`,
`RollingError`, `SettingsError`, invalid path, invalid enum text, or duplicate
file set across enabled file sinks) as a `ConfigError` carrying the failing
`DecodePath` and source `Blame`.

#### Scenario: Unknown key fails with config path blame
- **WHEN** config contains `logging.console.colour = "always"`
- **THEN** binding raises `ConfigError` naming `logging.console.colour` and its source origin

#### Scenario: Invalid rolling or queue limit reports exact key blame
- **WHEN** config sets `logging.queue.max_record_bytes` higher than `logging.queue.max_bytes`, or sets `logging.files.main.stem = "CON"`
- **THEN** binding raises `ConfigError` naming the offending config path and rule without opening any file

#### Scenario: Duplicate enabled file sets are rejected at bind time
- **WHEN** `logging.files.a` and `logging.files.b` resolve to the same directory, stem, and format while both are enabled
- **THEN** binding raises `ConfigError` identifying the duplicate file set
