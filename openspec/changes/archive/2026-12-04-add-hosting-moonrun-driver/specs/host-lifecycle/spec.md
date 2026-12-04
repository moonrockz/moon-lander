# Spec Delta

## MODIFIED Requirements

### Requirement: Driver selection by target

`@lander.run(command)` SHALL build the host and run it with the console driver on
native and js, and with the embedded driver on wasm and wasm-gc. One program source
MUST build on all four targets. `@lander.run` MUST NOT select the Moonrun driver: a
wasm program selects it explicitly through `moonrockz/moon-lander-hosting/moonrun`
(capability `moonrun-host-driver`). `@hosting.run` MUST stay available for tests and
MUST NOT end the process.

#### Scenario: Console driver on native

- **WHEN** a native program uses `@lander.run`, and the process gets SIGINT during the command
- **THEN** every started service gets its stop hooks, and the exit code is 130

#### Scenario: Embedded driver on wasm-gc

- **WHEN** the same program source builds for wasm-gc, and its command calls `stop_application()` and returns
- **THEN** the build passes, the stop phase runs, and the run ends with exit code 0

#### Scenario: Moonrun driver needs an explicit selection

- **WHEN** a wasm program uses `@lander.run`, and its command waits on the event loop
- **THEN** the embedded driver runs the program, and the run fails with `SuspendError` and exit code 1

### Requirement: Stop on wasm and wasm-gc

With the embedded driver on wasm and wasm-gc, the host SHALL NOT handle signals. The
lifetime MUST stop through a stop request from the application, or through a stop
probe that the embedder supplies. The cancellation checks MUST report the probe
result. The Moonrun driver on wasm handles signals as the capability
`moonrun-host-driver` specifies.

#### Scenario: Embedder probe

- **WHEN** a wasm-gc command calls `ctx.cancelled()` in a loop, and the embedder probe starts to report a stop
- **THEN** the next call gives `true`, and the stop phase runs after the command returns

#### Scenario: Command stops the host

- **WHEN** a wasm command under the embedded driver calls `stop_application()` and returns
- **THEN** the stop phase runs, and the run ends with exit code 0

### Requirement: Signal identity

With the console driver, the stop reason of a signal stop SHALL name the signal. SIGINT
and `CTRL_C_EVENT` MUST give `Interrupt`. SIGTERM and `CTRL_CLOSE_EVENT` MUST give
`Terminate`. SIGQUIT and `CTRL_BREAK_EVENT` MUST give `Quit`. On Windows js, SIGINT MUST
give `Interrupt`, SIGHUP `Terminate`, and SIGBREAK `Quit`. The Moonrun driver cannot
name the signal yet: its interim stop reason MUST be `Signal(Unidentified)`.

#### Scenario: Stop hook reads the signal

- **WHEN** a native command runs on Linux, the process gets SIGTERM, and a `stopping` hook reads the stop reason
- **THEN** the hook gets `Signal(Terminate)`

#### Scenario: Interim Moonrun exception

- **WHEN** a program under the Moonrun driver gets SIGTERM, and a `stopping` hook reads the stop reason
- **THEN** the hook gets `Signal(Unidentified)`

### Requirement: Second signal stops at once

After the console driver starts a graceful stop because of a signal, a second
handled signal SHALL end the process at once. The remaining hooks and events MUST NOT
run. The exit code MUST be the code of the second signal. On native, the end MUST
occur also while the command runs synchronous code that does not yield. As an interim
exception, a second signal under the Moonrun driver MUST NOT skip a stop hook.

#### Scenario: Two Ctrl-C presses

- **WHEN** the first SIGINT starts the stop phase, and a stop hook is slow, and a second SIGINT arrives
- **THEN** the process ends at once, the remaining stop hooks do not run, and the exit code is 130

#### Scenario: Second signal during synchronous native code

- **WHEN** a native command computes in a loop with no suspension point and no check, the process gets SIGINT, and then a second SIGINT
- **THEN** the process ends at once with exit code 130

#### Scenario: Interim Moonrun exception for a second signal

- **WHEN** a SIGINT starts the stop phase of a program under the Moonrun driver, a stop hook is slow, and a second SIGINT arrives before the shutdown timeout
- **THEN** the remaining stop hooks run, and the process ends by SIGINT

### Requirement: Exit codes

The host SHALL give one exit code per run: 0 for a clean run, 1 for an unhandled
failure, 2 for a configuration or usage error, 130 for a SIGINT or `CTRL_C_EVENT` stop,
143 for a SIGTERM or `CTRL_CLOSE_EVENT` stop, and 131 for a SIGQUIT or
`CTRL_BREAK_EVENT` stop. After a graceful signal stop, the console driver MUST end the
process with that code on every platform. Under the Moonrun driver, the process MUST
end by the signal. An application MUST be able to set its own code.

#### Scenario: Clean run

- **WHEN** all hooks and the command return without an error
- **THEN** the exit code is 0

#### Scenario: Configuration error

- **WHEN** the configuration build or a binding raises a configuration error
- **THEN** the exit code is 2, and no hosted-service hook runs when the error occurs before the start phase

#### Scenario: Unhandled command failure

- **WHEN** the command raises an error that is not a configuration or usage error
- **THEN** the stop phase runs, and the exit code is 1

#### Scenario: Application code

- **WHEN** the command sets the exit code 3 and returns
- **THEN** the exit code is 3

#### Scenario: Ctrl-C on Windows

- **WHEN** a native command runs on Windows and the console sends `CTRL_C_EVENT`
- **THEN** the stop phase runs, and the process exit code is 130

#### Scenario: Signal stop under the Moonrun driver

- **WHEN** a SIGTERM stops a program under the Moonrun driver
- **THEN** the run outcome has the exit code 1, and the process ends by SIGTERM with the shell status 143

### Requirement: Help and version on wasm and wasm-gc

With the embedded driver on wasm and wasm-gc, an argparse help or version request
SHALL return control to the embedder. The driver MUST write the help or version text
to standard output one time, MUST return an outcome with exit code 0 and no failures,
and MUST NOT end the process. With each driver, no configuration file is read, and the
services factory and hooks do not run. The Moonrun driver MUST end the process with
exit code 0.

#### Scenario: Help in an embedded run

- **WHEN** a wasm-gc embedder runs the host with the arguments `--help`
- **THEN** standard output contains the help text, `run_embedded` returns an outcome with exit code 0, no configuration file is read, and no factory or hook runs

#### Scenario: Version in an embedded run

- **WHEN** a wasm embedder runs a host whose command has a version, with the arguments `--version`
- **THEN** standard output contains the version text, and `run_embedded` returns to its caller with exit code 0

#### Scenario: Help under the Moonrun driver

- **WHEN** a wasm program under the Moonrun driver gets `--help`
- **THEN** standard output contains the help text one time, no factory or hook runs, and the process ends with exit code 0
