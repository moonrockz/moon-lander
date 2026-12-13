---
title: Authorization recipes
summary: Adapt tested patterns for role mapping, delegation, command hooks and stream checks.
order: 14
---
# Authorization recipes

Choose the operation you need to guard. The short examples below use
the [Reports test helpers](../../../tests/authorization-acceptance/policy_wbtest.mbt).
They supply a fixed clock, trusted test facts and resources. In your app,
use the caller, clock and policy from the host.

## Map a group to a role

Ana belongs to `team` and needs the `reader` role. Give her a conditional
grant for Atlas and map that group to the role in the same policy.

```moonbit notest
let f = reports()
let access = f.access()
let role = @auth.Role::parse("reader")
let group = @auth.Group::parse("team")
let grant = f.grant(f.atlas, f.read, requires=HasRole(role))
let request = @auth.Request::new(f.read, f.atlas)
let mapping = [(group, role), (group, role)]
let active = @auth.Authority::Current(
  @auth.Policy::new(
    f.profile,
    f.revision,
    entitlements=[f.read],
    resources=[(f.atlas, None)],
    grants=[grant],
    group_roles=mapping[:],
  ),
)
mapping.clear()
assert_true(active.decide(access, request, now=10L).allowed())
assert_false(f.policy([grant]).decide(access, request, now=10L).allowed())
```

The fixture repeats the pair to check that duplicates have no extra effect.
One pair is enough. Clearing the input array leaves the built snapshot
intact. A new policy without the mapping gives `NoCoveringGrant`.

## Give an agent one project

Copy the [complete delegation test](../../../tests/authorization-acceptance/guide_wbtest.mbt)
with the Reports helpers. The grant names the agent as actor and Ana as grantor.

```moonbit notest
let f = reports()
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
let caller = f.access(actor=agent)
let current = f.policy([grant])
let request = @auth.Request::new(f.read, f.atlas)
let decision = current.decide(caller, request, now=10L)
assert_eq(decision.reason, GrantMatched)
assert_true(decision.actor == Some(agent))
assert_true(decision.grantor == Some(f.actor))
assert_true(decision.grant == Some(grant.id))
assert_true(decision.revision == Some(f.revision))
let other = @auth.Request::new(f.read, f.sibling)
assert_false(current.decide(caller, other, now=10L).allowed())
assert_false(current.decide(f.access(), request, now=10L).allowed())
```

Expect a read on Atlas to succeed. A sibling read must fail. To adapt this
for the Report Generator, issue a separate grant for its verified `Service`
principal.

## Guard a command, stream or job

| Task | Pattern to copy | Success check | Refusal check |
| --- | --- | --- | --- |
| Guard a host command | [Command callback](commands.md) | One read | No reads |
| Share a rule between the UI and CLI | [Mediator hooks](commands.md) | Both paths run | Both raise `Forbidden` |
| Admit a connection | [Server callbacks](signalr.md) | Negotiation returns 200 | Missing identity returns 401 |
| Check a method argument | [Project guard](signalr.md) | Atlas returns a report | A sibling returns a generic error |
| Stop an expired stream | [Guard each item](signalr.md) | One item before expiry | No second item |
| Revoke queued work | [Worker handler](workers.md) | A current grant permits one read | Revoking the grant stops the same job |
| Explain an access decision | [Audit event](audit.md) | Record the matched grant | Omit the grant on refusal |

## Next steps

[Run the acceptance suite](testing.md) and [check the reason](troubleshooting.md)
if your results differ.
