# logging-sinks Delta Specification

## ADDED Requirements

### Requirement: Config-driven console host bridge
`moonrockz/moon-lander-hosting/logging` SHALL add config-driven entry points
(`run_configured` and `run_configured_with_session`) on `native` and `js`. They
SHALL parse CLI arguments and load `Config` before starting the session, bind
`SessionSettings` from the configured section (default `"logging"`, default
`base_dir` equal to `content_root`), and pass the logger or session to the host
factory. Existing `run` and `run_with_session` callers SHALL remain unchanged.

#### Scenario: Help and invalid config create no log files or lock markers
- **WHEN** a config-driven console host runs with `--help`, or with a configuration file that fails parsing or logging binding
- **THEN** no log directory, log file, or ownership marker is created, help exits with code 0, and config errors are written through the host's standard stderr failure reporter

#### Scenario: CLI override controls session filtering and file output end to end
- **WHEN** a config-driven console host maps `--log-level` to `logging.level`, loads a file defining `logging.files.main`, and runs with `--log-level Debug`
- **THEN** the session starts with the merged settings, delivers `Debug` records to the bound destinations, and drains and closes cleanly before process exit

#### Scenario: Post-config session preserves drain, signal, and completion guarantees
- **WHEN** a config-driven console host receives a first signal, suffers a factory or hook failure, or hits a shutdown timeout, with optional `signals` probe and `completed` callback
- **THEN** the started session drains unconditionally within its bound `drain_limit`, reports sink failures directly to stderr, preserves signal and failure exit-code precedence, and invokes `completed` once after finalization
