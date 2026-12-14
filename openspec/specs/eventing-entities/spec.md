# eventing-entities Specification

## Purpose

Manage a typed group of event-sourced actors in one scope. A caller can execute a command or query state by stable stream identity without keeping actor handles.

## Requirements

### Requirement: Local ownership
WHEN a caller addresses an entity by its typed key, the manager SHALL resolve the key to a stable stream and maintain at most one live writer for that stream within the manager.

#### Scenario: Equivalent keys
- **WHEN** two keys map to the same stream and two calls arrive during its first read
- **THEN** both calls share one startup and enter the same actor in admission order

#### Scenario: Distinct managers
- **WHEN** two managers open the same stream
- **THEN** each uses the store concurrency contract and neither claims a distributed lease

### Requirement: Independent activation
WHEN a stream needs recovery, the manager SHALL load its snapshot and subsequent events or replay its history under the existing decider rules without holding a registry operation across storage waits.

#### Scenario: Slow startup
- **WHEN** a store suspends recovery of A and a call arrives for warm B or cold C with capacity available
- **THEN** B and C can reply before A resumes

#### Scenario: Recoverable read error
- **WHEN** the shared startup reports a store error
- **THEN** all waiting callers receive the failure, the reservation clears after cleanup and a later call can retry

### Requirement: Bounded admission
WHEN an entity has pending callers, the manager SHALL bound waiting work, preserve a single deadline through activation, admission and reply, and distinguish capacity, timeout and terminal failure.

#### Scenario: Cancelled waiter
- **WHEN** a caller cancels while sharing activation with a second caller
- **THEN** the first command stays out of the mailbox and the second caller can complete

#### Scenario: Full queue
- **WHEN** a stream reaches its configured pending limit
- **THEN** a further nonwaiting request returns full without allocating a new actor

#### Scenario: Committed command
- **WHEN** a caller times out after admission
- **THEN** the manager does not retry the command or retract its effects

### Requirement: Command and state semantics
WHEN an entity accepts a call, the manager SHALL preserve decider results, metadata, conflict policy, current actor state queries and post-commit behavior.

#### Scenario: Conflict
- **WHEN** an external append wins before a command commits
- **THEN** the actor follows its configured retry limit and any committed reply carries only the winning batch

#### Scenario: No events
- **WHEN** a command returns a rejection or no change
- **THEN** no committed batch is published and a state query remains available

### Requirement: Idle retirement
WHEN a configured idle interval expires without pending or in-flight operations, the manager SHALL retire the actor, wait for cleanup and recover a later activation from persisted state.

#### Scenario: Arrival during retirement
- **WHEN** a command arrives after retirement starts but before cleanup ends
- **THEN** the command waits within its budget or fails explicitly and no replacement overlaps the old actor

#### Scenario: Late timer
- **WHEN** a timer for an earlier actor fires after a new activation
- **THEN** the new actor continues unchanged

### Requirement: Shutdown and failure
WHEN shutdown starts, the manager SHALL reject new work, resolve startup waiters, drain admitted work on graceful shutdown and join all owned actors before reporting success.

#### Scenario: Startup race
- **WHEN** a delayed activation completes after shutdown begins
- **THEN** the manager cleans it up and no live handle escapes

#### Scenario: Owner cancellation
- **WHEN** the owner scope cancels during processing
- **THEN** the actor scope cancellation rules apply, all waiters terminate and no replacement starts
