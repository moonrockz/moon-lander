## MODIFIED Requirements

### Requirement: Time limit constructors

The system SHALL make a time limit from a count of milliseconds and from a count of
seconds. It SHALL give the count of milliseconds back as an `Int` with no failure, so
that a caller can pass it to `moonbitlang/core/async`.

#### Scenario: From seconds

- **WHEN** code makes a time limit of 30 seconds
- **THEN** its millisecond count is 30 000

#### Scenario: Equal values

- **WHEN** code makes one time limit of 1 500 milliseconds and parses another from `1.5s`
- **THEN** the two limits are equal, and each compares less than a limit of 2 seconds
