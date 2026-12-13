---
title: Workers and delegation
summary: Queue a report, revoke the worker grant and prove that a restarted worker performs no read.
order: 11
---
# Workers and delegation

Ana schedules a report. The Report Generator runs without her interactive
session. Use a verified `Service` principal for the generator or `Agent`
for the Analysis Assistant. Record Ana as the person who delegated access.

```mermaid
sequenceDiagram
  participant App as Reports
  participant Queue
  participant Policy
  participant Worker
  App->>Policy: Check permission to schedule
  App->>Queue: Store operation, target and workflow version
  App->>Policy: Revoke the worker grant
  Queue->>Worker: Deliver the old job after restart
  Worker->>Policy: Load current authority
  Policy-->>Worker: Revision r2 without the grant
  Worker->>Worker: Record refusal and skip the read
```

## 1. Grant the worker its own access

In the [delegation test](../../../tests/authorization-acceptance/guide_wbtest.mbt),
`f.actor` is Ana. The agent has its own subject. Its grant is exact and
covers only one operation.

```moonbit notest
let agent : @auth.Principal = {
  issuer: f.profile.issuer,
  subject: @auth.Subject::parse("analysis-assistant"),
  kind: Agent,
}
let grant = @auth.Grant::new(
  @auth.GrantId::parse("assistant-read"),
  actor=agent,
  grantor=f.actor,
  resource=f.atlas,
  entitlement=f.read,
)
```

Verify that the agent can read Atlas and cannot read its sibling. The
grant does not give Ana that right. The application separately checks who
may create grants, schedule work or approve a pending action.

## 2. Queue work and revoke the grant

Follow the [worker test](../../../tests/authorization-acceptance/worker_wbtest.mbt).
It uses an in-memory queue to simulate a restart. The workflow stays at
version 1 while the policy changes to revision `r2`.

```moonbit notest
let queue : Array[Job] = [{ pinned_workflow: 1, request, }]
let next = @auth.Revision::parse("r2")
current = f.policy([], revision=next)
effects = 0
```

Persist the requested work. Do not persist a bearer token or an earlier
`Allow` as authority. A timer, workflow or file event can start a check.
It cannot give the worker permission.

## 3. Check at dispatch

Authenticate the worker again. Resolve the job's target and load the
current grants inside the handler. The fixture represents this lookup
with a variable and the report read with an effect counter.

```moonbit notest
let worker : @actors.RequestActor[Job, @auth.Decision] = scope.respond(job => {
  let d = current.decide(caller, job.request, now=10L)
  if d.allowed() {
    effects += 1
  }
  d
})
```

In a real handler, supply current Unix time in place of `10L`. If the
operation must be atomic with revocation, coordinate the check and write
in the application's authority store.

## 4. Verify the effect count

| Dispatch | Expected result | New reads |
| --- | --- | ---: |
| Old job after revocation | `NoCoveringGrant` at `r2` | 0 |
| Policy store unavailable | `AuthorityUnavailable` | 0 |
| Current delegation restored | `GrantMatched` | 1 |

Keep observation separate from disclosure. A folder watcher can have
permission to observe a change without permission to send the file to an agent.

## Next steps

[Record the actor and grantor](audit.md) or
[run the restart scenario](testing.md).
