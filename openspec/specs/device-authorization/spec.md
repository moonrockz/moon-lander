# device-authorization Specification

## Purpose

Let a host request device approval, limit polling and keep an application credential only when the user requests it.

## Requirements

### Requirement: Device challenge

WHEN the provider gives a challenge, the client SHALL validate its codes, expected verification address, expiry and polling interval before returning a prompt. The client SHALL keep the device code separate from the prompt.

#### Scenario: Review on a second device

- **WHEN** the response has a user code, device code, expected address and a lifetime longer than five seconds with no interval
- **THEN** the prompt gives the user code, address and expiry and the first poll waits at least five seconds

#### Scenario: Interval reaches expiry

- **WHEN** the first or next poll would start at or after expiry
- **THEN** the client ends without another poll

#### Scenario: Invalid challenge

- **WHEN** the address differs from the configured address or the clock calculation would overflow
- **THEN** the client refuses the challenge without showing the reply

### Requirement: Bounded approval

WHILE a host serializes changes to an active grant, the client SHALL allow at most one outstanding poll and wait the full interval from receipt on a monotonic clock. The client SHALL reject results after cancellation, refusal or expiry and release a successful result at most once.

#### Scenario: Provider requests less traffic

- **WHEN** a poll returns pending and the next two polls request a slow down
- **THEN** the interval stays the same for pending and increases by five seconds for each slow down

#### Scenario: Approval arrives late

- **WHEN** cancellation or expiry precedes a successful response
- **THEN** the client discards the response and makes no further request

#### Scenario: Replacement grant

- **WHEN** an earlier grant returns the same poll number as the active grant
- **THEN** the active grant ignores the old result and accepts its own successful response only once

### Requirement: Scoped credential storage

The system SHALL use a temporary credential by default and require an explicit save to a secure store under an application scope and opaque reference. The system SHALL distinguish absence, unavailability and operation failure and keep secrets out of errors, display output and command arguments.

#### Scenario: Separate applications

- **WHEN** two applications save credentials with the same reference and one replaces then removes its own value
- **THEN** the second application can still read its original value and repeated removal by the first is safe

#### Scenario: Check before saving

- **WHEN** a host checks an exact application key before offering reuse
- **THEN** the check makes no change and distinguishes a missing entry from an unavailable store
- **AND** a later failure to save is reported independently

#### Scenario: Unavailable host

- **WHEN** the secure store is locked, missing or unsupported
- **THEN** temporary use remains possible and a save does not report success or write a file

#### Scenario: Host selection

- **WHEN** a host selects a managed store or the native store
- **THEN** each read, save and removal uses only that store and that exact application key
