# Spec Delta

## Purpose

Run a Moon-Lander host on wasm under Moonrun and `moonx` with the
`moonbitlang/core/async` event loop, so that hosted services and commands can wait,
and so that a signal from Moonrun gives a graceful stop. The embedded driver stays
the default on wasm.

```text
target    default driver   Moonrun driver (explicit)
native    console          not available
js        console          not available
wasm      embedded         available: event loop, signals, shutdown timeout
wasm-gc   embedded         not available
```

## ADDED Requirements

### Requirement: Moonrun driver on wasm

A wasm program SHALL run a host with the Moonrun driver on the
`moonbitlang/core/async` event loop. Hooks and the command MUST run in the same
order and with the same failure, stop-reason and exit-code rules as `run`. A hook
or a command MAY wait. After the run and its failure reports, the driver MUST end
the process with the exit code of the run.

#### Scenario: Service that waits

- **WHEN** a hosted service starts an accept loop that waits for connections, and the command waits for a stop request
- **THEN** the run does not fail with `SuspendError`, and the start hooks complete in registration order

#### Scenario: Command completes

- **WHEN** the command of a program under the Moonrun driver waits 10 ms on the event loop and returns
- **THEN** the stop hooks run in reverse order, and the process ends with exit code 0

#### Scenario: Help request

- **WHEN** a program under the Moonrun driver gets `--help`
- **THEN** the driver writes the help text one time, runs no factory or hook, and ends the process with exit code 0

### Requirement: Explicit driver selection

A program SHALL select the Moonrun driver explicitly. The embedded driver MUST stay
the default on wasm and the only driver on wasm-gc. The Moonrun driver MUST build
only for wasm.

#### Scenario: Default stays embedded

- **WHEN** a wasm program calls `run_embedded` and its command waits
- **THEN** the run fails with `SuspendError` and exit code 1, as before this change

#### Scenario: Wrong target

- **WHEN** a program that selects the Moonrun driver builds for wasm-gc
- **THEN** the build fails, because the driver does not exist on wasm-gc

### Requirement: Portable embedded modules

A wasm module that calls only `run_embedded` SHALL NOT import a function from the
Moonrun runtime modules, so that a WebAssembly runtime other than Moonrun can load
it.

#### Scenario: Embedded example outside Moonrun

- **WHEN** the embedded example of `moonrockz/moon-lander-hosting` builds for wasm
- **THEN** its import section has no import from the module `moonbitlang/async`, and a WASI runtime other than Moonrun runs it to exit code 0

### Requirement: Signals under Moonrun

The Moonrun driver SHALL handle SIGINT and SIGTERM that Moonrun delivers. The first
signal MUST be a stop request with the reason `Signal(kind)`: the command task is
cancelled and every started service gets its stop hooks. The exit code MUST be the
code of the signal kind. A second signal MUST end the process at once with its own
exit code.

#### Scenario: Interrupt during the command

- **WHEN** a program under `moonx` waits in its command, and the process gets SIGINT
- **THEN** every started service gets its stop hooks, the stop reason is `Signal(Interrupt)`, and the exit code is 130

#### Scenario: Terminate during the command

- **WHEN** the same program gets SIGTERM
- **THEN** the stop reason is `Signal(Terminate)`, and the exit code is 143

#### Scenario: Second signal

- **WHEN** a stop hook waits, and the process gets a second SIGINT
- **THEN** the process ends at once with exit code 130, and no later hook runs

### Requirement: Shutdown timeout under Moonrun

The Moonrun driver SHALL apply the shutdown timeout of the host to the stop phase,
with the same timeout report and exit code as `run`.

#### Scenario: Stop hook that does not end

- **WHEN** the shutdown timeout is 100 ms, and a stop hook waits for 10 seconds
- **THEN** the driver cancels the hook after about 100 ms, reports the timeout on standard error, and ends the process with exit code 1

#### Scenario: Timeout after a signal

- **WHEN** a SIGTERM starts the stop phase, and the shutdown timeout ends
- **THEN** the process ends with exit code 143

### Requirement: Documented Moonrun policy

The hosting documentation SHALL give a minimal Moonrun policy for a hosted program
and the `moonx` command that uses it. The documented command MUST run as written.

#### Scenario: Example under a policy

- **WHEN** a user runs the documented `moonx` command with the documented policy, and sends SIGINT after the start
- **THEN** the program starts, stops gracefully and ends with exit code 130
