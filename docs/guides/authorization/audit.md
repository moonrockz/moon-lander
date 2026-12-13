---
title: Audit an access decision
summary: Capture the operation, target and reason without putting credentials in the log.
order: 12
---
# Audit an access decision

Ana asks why the Analysis Assistant read Atlas. Use the decision that
guarded the read. A new decision made today could use a different policy
and give a different answer.

## 1. Choose the evidence

Read the [decision fields](api:moonrockz/moon-lander-core/authorization#Decision)
before you call `require()` if you need to record refusals too.

| Field | When available | Use |
| --- | --- | --- |
| `entitlement`, `resource` | Always | Identify the operation and tenant-scoped target |
| `outcome()`, `reason` | Always | Distinguish a refusal from a failed lookup |
| `actor` | Verified access supplied | Identify the person, service or agent |
| `revision` | Current policy loaded | Find the policy snapshot |
| `grant` | Allow only | Find the matching assignment |
| `grantor` | Allow through a delegated grant | Identify who delegated the authority |

## 2. Check an allowed record

This [agent example](../../../tests/authorization-acceptance/guide_wbtest.mbt)
binds the decision to the agent, Ana, the matching grant and its policy.

```moonbit notest
let decision = current.decide(caller, request, now=10L)
assert_eq(decision.reason, GrantMatched)
assert_true(decision.actor == Some(agent))
assert_true(decision.grantor == Some(f.actor))
assert_true(decision.grant == Some(grant.id))
assert_true(decision.revision == Some(f.revision))
```

When several grants match, the evaluator records the lexically first grant
ID. The record identifies one sufficient grant. Other grants may also
permit the operation.

## 3. Log an unmatched grant

Import `moonrockz/moon-lander-logging` as `@logging` and the authorization
package as `@auth`. This helper writes one type of event to a restricted
[structured log](../../../pkgs/logging/README.mbt.md). It selects four
fields from the decision so the log never needs the original credential.

```moonbit notest
fn log_unmatched_grant(logger : &@logging.Logger, d : @auth.Decision) -> Unit {
  guard d.reason == NoCoveringGrant else { return }
  logger.info("NoCoveringGrant for {Operation} on {Tenant}/{Kind}/{Resource}", [
    Json(d.entitlement.text()),
    Json(d.resource.tenant.text()),
    Json(d.resource.kind.text()),
    Json(d.resource.id.text()),
  ])
}
```

Pass the decision to this helper before enforcing it. A revoked Atlas
grant produces the following message when no other grant covers the read.

```text
NoCoveringGrant for reports.read on North/project/Atlas
```

The [memory logger test](../../../tests/authorization-acceptance/guide_wbtest.mbt)
checks every property. An allow or provider outage produces no event of
this type. Handle those outcomes separately.

## 4. Correlate a worker decision

For a job audit, the application can also record the actor, revision and
job ID. This example shows a separate record for a revoked job.

```json
{
  "event": "report.access",
  "job": "j17",
  "actor": "worker-3",
  "tenant": "North",
  "project": "Atlas",
  "operation": "reports.read",
  "revision": "r2",
  "outcome": "Deny",
  "reason": "NoCoveringGrant"
}
```

Use opaque identifiers. Omit absent values. Keep credentials, raw claims
and report contents out of the event. Restrict access to the log and set
retention in the application.

> [!NOTE]
> An allow records permission to attempt the operation. Record completion
> separately if you must prove that the report was delivered.

## Next steps

[Investigate unexpected access](troubleshooting.md) or
[test refusal evidence](testing.md).
