# service-plugins Specification

## Purpose

Service plugins let an application run a hosted service that comes from MoonBit code,
a wasm module or native code, with one contract, one lifecycle and one set of failure
rules.

The scenarios use one example: the plugin `heartbeat`. It gets an interval in its
settings, counts one beat at each tick, and answers the event `heartbeat.count`
with the count.

```text
host start hook   -> describe, start(settings)      next step: wake after 1 s
1 s later         -> tick(now)                      next step: wake after 1 s
application event -> handle(heartbeat.count)        reply "1"
host stop hook    -> stop(reason), release
```

## Requirements

### Requirement: One contract for every plugin kind

The system SHALL drive every plugin through the operations `describe`, `start`,
`handle`, `tick` and `stop`. The operations MUST have the same meaning for each plugin
kind and for each placement. The application MUST be able to change the kind or the
placement with no change to the code that sends events.

#### Scenario: Same service as three kinds

- **WHEN** the heartbeat service runs as MoonBit code, as a wasm module and as linked native code, with the same settings, ticks and events
- **THEN** the three runs give the same replies and the same next steps

#### Scenario: Change the placement

- **WHEN** an application moves the native heartbeat plugin from the host process to a worker process
- **THEN** the code that sends `heartbeat.count` does not change, and it gets the same reply

### Requirement: Description before start

The host SHALL call `describe` one time before `start`. The description MUST give the
contract version, the plugin name, the plugin version and the names of the events that
the plugin accepts. The host MUST refuse a contract version that it does not support
and a description that is not valid, before it calls `start`.

#### Scenario: Unsupported contract version

- **WHEN** a plugin describes contract version 2, and the host supports only version 1
- **THEN** the start fails with an error that names the plugin and both versions, and the host does not call `start`

#### Scenario: Invalid plugin name

- **WHEN** a plugin describes an empty name
- **THEN** the start fails with an error that names the broken rule, and the host does not call `start`

### Requirement: One call at a time

The host SHALL make one call at a time to a plugin instance. Events that arrive during
a call MUST wait and run in arrival order. A tick that becomes due MUST take its place
in the same order. A sender that is cancelled while it waits MUST NOT reach the plugin.

#### Scenario: Events during a call

- **WHEN** two events arrive in the order A, B while a `tick` call is in progress
- **THEN** the plugin gets A after the tick ends, and then B

#### Scenario: Cancelled sender

- **WHEN** a sender waits behind another call, and its task is cancelled
- **THEN** the plugin does not get that event, and the next event runs normally

### Requirement: The plugin asks for its next tick

Each successful `start`, `handle` and `tick` call SHALL give the next step: idle, wake
after a time limit, or finished. The latest next step MUST replace the earlier one. The
host MUST call `tick` when the time limit ends, with the time in milliseconds since the
plugin started. An idle plugin MUST get no tick.

#### Scenario: Repeated tick

- **WHEN** `start` and each `tick` give "wake after 1 second"
- **THEN** the host calls `tick` about 1 second after the end of each call

#### Scenario: Idle replaces a tick

- **WHEN** `start` gives "wake after 1 second", and a `handle` call before that time gives "idle"
- **THEN** the host calls no `tick`

#### Scenario: Zero wake time

- **WHEN** a call gives "wake after 0 ms"
- **THEN** the host treats it as a broken contract, and the plugin fails

### Requirement: Finished plugin

After a plugin gives the next step "finished", the host SHALL make no more calls to it
and SHALL release it. A later event MUST fail at the sender. The host MUST continue to
run.

#### Scenario: Event after finished

- **WHEN** a `tick` gives "finished", and the application then sends `heartbeat.count`
- **THEN** the sender gets an error that says the plugin finished, and the host continues to run

### Requirement: Events and replies

The application SHALL send an event with a name and payload bytes, and get reply bytes.
An event name that the plugin did not describe MUST fail at the sender, with no call to
the plugin. A plugin MUST be able to reject one event with a message. A rejected event
MUST NOT stop the plugin and MUST NOT change its next step.

#### Scenario: Reply

- **WHEN** the application sends `heartbeat.count` after three ticks
- **THEN** it gets the reply bytes `3`

#### Scenario: Unknown event

- **WHEN** the application sends `heartbeat.reset`, and the description does not hold that name
- **THEN** the sender gets an error that names the event, and the plugin gets no call

#### Scenario: Rejected event

- **WHEN** the plugin rejects an event with the message "bad payload"
- **THEN** the sender gets an error with that message, and the next tick occurs at its planned time

### Requirement: Call limit

The application SHALL be able to set a time limit for each call. The default MUST be 5
seconds. When the kind and placement can stop a call, the host MUST stop it at the
limit, and the plugin fails. Otherwise the host MUST log a warning when a call ends
after the limit. The running plugin MUST tell the application which of the two applies.

#### Scenario: Enforced limit

- **WHEN** the limit is 100 ms, and a wasm plugin in a native host does not return from `handle`
- **THEN** the call ends after about 100 ms, and the plugin fails with a limit error

#### Scenario: Limit that cannot be enforced

- **WHEN** the limit is 100 ms, and a MoonBit plugin in the host process returns from `handle` after 300 ms
- **THEN** the sender gets the reply, and the log has a warning with the plugin, the operation and both times

#### Scenario: Read the enforcement

- **WHEN** an application asks a running native plugin in the host process if its call limit is enforced
- **THEN** the answer is no

### Requirement: Plugin as a hosted service

The system SHALL run each plugin as one hosted service with its own service name. The
start hook MUST complete only after `start` succeeds. The stop hook MUST wait for the
call in progress, call `stop` with the stop reason, and release the plugin. The normal
start order, stop order and shutdown timeout of the host MUST apply.

#### Scenario: Order with other services

- **WHEN** a host has the services `store`, `heartbeat` and `web` in that order, and `heartbeat` is a plugin
- **THEN** the plugin starts after `store` and before `web`, and it stops after `web` and before `store`

#### Scenario: Stop reason

- **WHEN** a SIGTERM stops a native host
- **THEN** the plugin gets `stop` with the reason "signal"

### Requirement: Settings from configuration

The application SHALL supply the settings bytes of a plugin in its start hook, with
access to the loaded configuration. A failure to make the settings MUST fail the start
with no call to the plugin.

#### Scenario: Interval from a configuration file

- **WHEN** the configuration has `heartbeat.interval = "250ms"`, and the application makes the settings from that key
- **THEN** the plugin gets that interval in `start`

### Requirement: Failed plugin start

When a plugin cannot load, describe itself or start, the host SHALL fail its start with
an error that names the hosted service and the plugin operation. The plugin MUST be
released. The services that already started MUST get their stop hooks, and the exit
code MUST be 1.

#### Scenario: Start failure

- **WHEN** the plugin fails `start` with the message "no interval"
- **THEN** the report holds the service name, the operation `start` and the message, the earlier services stop, and the exit code is 1

### Requirement: Plugin failure after start

A plugin SHALL count as failed after start when it reports a failure, breaks the
contract, traps, passes an enforced limit or loses its worker. The host MUST then log
the failure, make no more calls to the plugin, fail the waiting senders, and stop with
exit code 1. The stop hooks of the other services MUST run.

#### Scenario: Trap in a tick

- **WHEN** a wasm plugin traps in `tick` while the host command waits
- **THEN** the log names the service and the trap, the host runs its stop phase, and the exit code is 1

#### Scenario: Waiting sender

- **WHEN** a plugin fails while a second sender waits for its turn
- **THEN** the second sender gets an error that says the plugin failed, and its event does not reach the plugin

### Requirement: Plugin logs

A plugin SHALL be able to write log entries with a level and a text. The host MUST
write them to the application logger with the hosted-service name. Entries that a
plugin writes during a call MUST reach the logger before the sender gets the reply.

#### Scenario: Log entry during a call

- **WHEN** a plugin writes the entry "slow disk" at the warning level in `handle`
- **THEN** the application logger gets that text and level with the service name before the sender gets its reply

### Requirement: Contract rules without a host

The call order, the next-step rules, the failure rules and the message encoding SHALL
be available on wasm, wasm-gc, js and native. A test MUST be able to check them with
explicit time, and with no event loop, process or engine.

#### Scenario: Deterministic session test

- **WHEN** a test on wasm-gc gives the session a start reply "wake after 1 second", then the time 999 ms, then the time 1000 ms
- **THEN** the session asks for no call at 999 ms, and for one `tick` at 1000 ms
