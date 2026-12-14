# Tasks

## 1. Recover two independent streams

Bead: lander-cp3.1

- [x] 1.1 Add a typed manager in the Eventing actor bridge with checked limits and private stream ownership. Exercise a command, warm state query and reopen against the in-memory store in tests/eventing-acceptance.
- [x] 1.2 Separate reservation and recovery. Hold A at an acknowledgement and verify a second A shares startup while B completes. Verify a failed startup clears its reservation only after cleanup.
- [x] 1.3 Document the two-stream example and manager-local ownership. Compile it and check generated interfaces and the Eventing area gate on four targets.

## 2. Bound admission and retire entities

Bead: lander-cp3.2

- [x] 2.1 Implement pending limits and one deadline. Verify capacity boundaries, cancellation on each side of admission, no duplicate after timeout, conflict recovery and metadata forwarding.
- [x] 2.2 Add idle retirement and generation checks. Use virtual time and acknowledgements to verify an old timer cannot stop a replacement and a command during cleanup never overlaps two writers.
- [x] 2.3 Close ingress before drain. Test late startup, terminal replies, owner cancellation, failed cleanup and independent waiters. Document shutdown guarantees and pass the actor and Eventing gates.

## 3. Run projection and archive jobs

Bead: lander-cp3.3

- [x] 3.1 Add typed progress and bounded job passes to the hosting bridge. Verify wake coalescing, ordered positions, independent prefixes, divergence and failed sink commits with deterministic drivers.
- [x] 3.2 Exercise eligibility, failed verification and cancellation before eviction with a fake archive sink. Verify stop joins work, retry resumes at the committed cursor and existing hosted projections retain their behavior.
- [x] 3.3 Document the client adapter boundary and rollback. Verify the public interfaces, portable examples and a downstream consumer, then run mise run check and mise run openspec:validate.
