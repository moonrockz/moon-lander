# eventing-maintenance Specification

## Purpose

Let a host schedule bounded projection and archive work against a caller-supplied source and retain progress through interruption.

## Requirements

### Requirement: Bounded execution
WHEN a host starts maintenance, the service SHALL accept explicit schedules, positive work limits and caller-supplied operations and prevent overlapping passes for the same job.

#### Scenario: Concurrent wakes
- **WHEN** two wakes arrive during a pass limited to ten records with more work pending
- **THEN** one pass handles at most ten records and a later pass can resume without a concurrent copy

#### Scenario: Invalid policy
- **WHEN** a caller supplies a zero batch size
- **THEN** construction fails with a typed error before a job starts

### Requirement: Source-specific progress
WHEN a pass reports durable output, the service SHALL expose its committed progress using the source cursor type and distinguish caught up, pending, failed and rebuild required.

#### Scenario: Different position types
- **WHEN** one job consumes an ordered store and another consumes independent stream revisions
- **THEN** each resumes with its own cursor and no conversion to a synthetic global position

#### Scenario: Interrupted output
- **WHEN** the sink fails before committing report rows and progress
- **THEN** the last committed cursor remains valid and a retry can safely repeat that work

#### Scenario: Divergence
- **WHEN** a source cannot validate a saved prefix
- **THEN** the job reports rebuild required and does not advance past the mismatch

### Requirement: Archive policy and shutdown
WHEN a host runs archive work, the service SHALL require caller-defined eligibility and verification, retain failed work for retry and stop scheduling and join running work at shutdown.

#### Scenario: Hold
- **WHEN** a policy declines eviction for a stream
- **THEN** the job reports a skip and leaves its detail available

#### Scenario: Cancellation
- **WHEN** a host cancels during verification
- **THEN** the service starts no eviction, joins cleanup and retains the prior committed progress
