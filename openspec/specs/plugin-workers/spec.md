# plugin-workers Specification

## Purpose

Plugin workers run a plugin in its own process, so a crash or a stuck call in the plugin
does not end or block the host.

```text
host process                              worker process
session -> channel -> stdin/stdout frames -> serve loop -> plugin
                      stderr             -> host logger
```

## Requirements

### Requirement: Worker placement

The system SHALL run a plugin of each kind in a worker process of a native host. The
application MUST give the worker program and its arguments explicitly. The application
MUST be able to use a separate worker program or a worker mode of its own program. The
host MUST start one worker for each plugin.

#### Scenario: Separate worker program

- **WHEN** an application gives the path of a program that serves the linked Zig heartbeat plugin
- **THEN** the host starts that program, and the plugin runs as a hosted service

#### Scenario: Missing worker program

- **WHEN** the given program does not exist
- **THEN** the host start fails with an error that names the service and the program, and the exit code is 1

### Requirement: Host stays responsive

While a worker runs a call, the host SHALL continue to run its other services, timers
and signal handling.

#### Scenario: Slow call in a worker

- **WHEN** a call in a worker takes 2 seconds, and another service has a timer of 100 ms
- **THEN** the timer of the other service continues to run during the call

### Requirement: Enforced call limit in a worker

The host SHALL enforce the call limit of each plugin in a worker, for each kind. At the
limit, the host MUST end the worker process by force, and the plugin fails.

#### Scenario: Stuck native call

- **WHEN** the call limit is 200 ms, and a native plugin in a worker does not return from `handle`
- **THEN** the host ends the worker after about 200 ms, the sender gets a limit error, the stop phase runs, and the exit code is 1

### Requirement: Host survives a worker crash

When a worker ends before its stop, the host SHALL treat the plugin as failed. The log
MUST hold the service name, the operation in progress if there is one, and the exit code
or the signal of the worker. The host process MUST complete its stop phase.

#### Scenario: Crash in a native call

- **WHEN** a native plugin in a worker reads an invalid address in `handle`
- **THEN** the sender gets an error, the log names the service and how the worker ended, the stop hooks of the other services run, and the exit code is 1

### Requirement: Worker messages

The host and the worker SHALL exchange framed messages on the standard input and output
of the worker. Each frame MUST have a fixed mark, a version and a length. The host MUST
refuse a frame with a wrong mark, an unsupported version, a length over the frame limit
or an unexpected reply. The default frame limit MUST be 16 MiB, and the application MUST
be able to change it.

#### Scenario: Other text on standard output

- **WHEN** a plugin in a worker writes plain text to standard output
- **THEN** the host fails the plugin with an error that names the broken message, and it does not read the text as a reply

#### Scenario: Frame over the limit

- **WHEN** a reply has a length of 20 MiB, and the limit is 16 MiB
- **THEN** the host fails the plugin and does not allocate 20 MiB for the reply

#### Scenario: Different versions

- **WHEN** a host starts a worker program that has an older message version
- **THEN** the start fails with an error that names both versions

### Requirement: Worker standard error

The host SHALL write each line that a worker writes to standard error to the application
logger at the warning level, with the service name. A line longer than 8 KiB MUST be cut
and marked.

#### Scenario: Native library message

- **WHEN** a library in the worker writes "cache miss" to standard error
- **THEN** the application logger gets that text at the warning level with the service name

### Requirement: Worker environment

A worker SHALL get only the environment variables that the application gives, and the
variables that the platform needs to start a process. It MUST NOT get the other
variables of the host.

#### Scenario: Host secret

- **WHEN** the host has the variable `ACME_TOKEN`, and the application does not give it to the worker
- **THEN** the plugin in the worker cannot read `ACME_TOKEN`

### Requirement: Worker stop

After the `stop` call, the host SHALL close the standard input of the worker and wait for
its end. When the worker does not end within the call limit, or when the shutdown timeout
ends, the host MUST end it by force. The host run MUST NOT end before the worker process
ends.

#### Scenario: Clean stop

- **WHEN** the host stops, and the plugin completes `stop`
- **THEN** the worker ends with exit code 0, and no worker process stays after the host run

#### Scenario: Shutdown timeout

- **WHEN** the shutdown timeout ends during the `stop` call of a worker
- **THEN** the host ends the worker by force, and no worker process stays after the host run

### Requirement: Console signals belong to the host

A worker SHALL ignore the console interrupt and the termination signal, so a signal to
the whole process group does not end a plugin before its `stop` call. The host decides
when the worker ends.

#### Scenario: Ctrl-C in a terminal

- **WHEN** a user presses Ctrl-C, and the terminal sends the interrupt to the host and to its worker
- **THEN** the plugin gets its `stop` call, the worker ends with exit code 0, and the exit code of the host is 130

### Requirement: Worker ends with its host

When the host process ends without a stop, the worker SHALL end after its current call,
because its standard input closes.

#### Scenario: Host is killed

- **WHEN** SIGKILL ends the host while its worker has no call in progress
- **THEN** the worker process ends within 1 second
