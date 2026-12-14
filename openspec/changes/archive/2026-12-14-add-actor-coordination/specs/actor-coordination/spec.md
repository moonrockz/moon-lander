# actor-coordination Specification

## Purpose

Coordinate independent typed calls across worker pools or actors with explicit completion policies, bounded concurrency, end-to-end deadlines, cancellation, and pure result aggregation.

For example, an application loading a multi-workspace board can scatter four independent workspace reads, return as soon as all four succeed or a quorum settles, cancel any redundant in-flight calls, and combine the collected replies with a pure reducer.

## ADDED Requirements

### Requirement: Bounded scatter-gather fan-out
The coordinator SHALL accept a non-empty list of typed branches with stable branch identities and a checked positive concurrency limit (`FanOutLimit`). It SHALL start at most the configured limit of branches concurrently and reject an empty branch list or non-positive limit with a typed error before invoking any branch.

#### Scenario: Invalid configuration
- **WHEN** a caller supplies an empty branch list, duplicate branch identities, or a non-positive concurrency limit
- **THEN** coordination fails with a typed configuration error before any branch starts

#### Scenario: Concurrency bound respected
- **WHEN** six independent branches run with a concurrency limit of two
- **THEN** at most two branches execute at the same time and all six complete in deterministic branch identity order in the result

### Requirement: Completion policies
The coordinator SHALL support four completion policies: `All`, `FirstSuccessful`, `Quorum(QuorumCount)`, and `BestEffort`. It SHALL reject a quorum count that is non-positive or exceeds the branch count. When the policy settles or becomes impossible to satisfy, the coordinator SHALL cancel remaining unstarted and active branches cooperatively and return the settled outcome.

#### Scenario: FirstSuccessful short-circuits slow branches
- **WHEN** three branches run under `FirstSuccessful` and the second branch succeeds while the first and third remain active
- **THEN** the coordinator returns the second branch result immediately and requests cancellation of the first and third branches

#### Scenario: Quorum settles and fails early when unreachable
- **WHEN** four branches run under `Quorum(3)` and two branches fail
- **THEN** the coordinator stops waiting for the remaining two branches, cancels them, and reports quorum failure with the recorded branch outcomes

#### Scenario: BestEffort returns partial results at deadline
- **WHEN** four branches run under `BestEffort` with a deadline and two succeed before expiry while two remain active
- **THEN** the coordinator cancels the remaining two branches and returns the two successes alongside expiry outcomes for the unfinished branches

#### Scenario: All fails fast on required branch failure
- **WHEN** three branches run under `All` and one branch fails
- **THEN** the coordinator requests cancellation of the remaining active branches and returns the failure outcome without waiting for slow branches

### Requirement: End-to-end coordination deadline and cancellation
WHEN a caller supplies a coordination deadline, the coordinator SHALL propagate that monotonic deadline to every branch invocation and SHALL never start a branch at or after expiry. External cancellation of the coordinator SHALL cancel all active and pending branches and settle without leaking tasks.

#### Scenario: Deadline expires before remaining branches start
- **WHEN** four branches run with concurrency limit two and the deadline expires while the first two execute
- **THEN** branches three and four never start and are recorded as expired

#### Scenario: Caller cancels an active scatter-gather
- **WHEN** the owning scope cancels an in-flight coordination run
- **THEN** all active branches receive cancellation and the coordinator completes cleanup without leaving background tasks running

### Requirement: Partitioned map-reduce over scatter-gather
The coordinator SHALL provide a typed `map_reduce` helper built on scatter-gather that dispatches independent partitions, collects outcomes according to the completion policy, and folds succeeded partition values with a caller-supplied pure reducer in deterministic partition order.

#### Scenario: Deterministic reduction order
- **WHEN** four partitions finish in reverse order (4, 3, 2, 1) under `All`
- **THEN** the reducer receives the four partition results in original partition order (1, 2, 3, 4)

#### Scenario: Portable across all targets
- **WHEN** scatter-gather and map-reduce run with in-memory async call closures on `wasm`, `wasm-gc`, `js`, and `native`
- **THEN** all four targets produce identical branch outcomes and reduced values without process or network I/O
