## MODIFIED Requirements

### Requirement: Time limits follow the clock of the engine

A sleep SHALL end at or after its time on the clock of the engine. On a real host
clock, which counts whole milliseconds, a sleep MAY end at most 1 ms before its time;
on a virtual clock it MUST NOT end early. A time limit SHALL cancel a step that does
not end in time, wait until the step ends, and then raise the given error. Its
optional form SHALL give no value in that case. A step that ends in time SHALL give
its result or its error unchanged.

#### Scenario: The step is too slow
- **WHEN** a step waits 1,000 ms inside a time limit of 50 ms with a given error
- **THEN** the step gets a cancellation at 50 ms on a virtual clock, or at or after 49 ms and before 1,000 ms on a real host clock, and the limit raises the given error

#### Scenario: The step ends in time
- **WHEN** a step waits 10 ms inside a time limit of 1,000 ms and gives a value
- **THEN** the limit gives that value

#### Scenario: The optional form
- **WHEN** a step waits 1,000 ms inside an optional time limit of 50 ms
- **THEN** the limit gives no value and raises no error

#### Scenario: The clock moves with a sleep
- **WHEN** a task reads the clock, sleeps 20 ms and reads the clock again
- **THEN** the second value is 20 or more above the first on a virtual clock, and 19 or more on a real host clock
