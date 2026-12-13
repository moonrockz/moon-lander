---
title: Entitlement hierarchies
summary: Let a manager edit and read reports while keeping publication a separate operation.
order: 5
---
# Entitlement hierarchies

An editor can read a draft in Atlas. A reader cannot edit it. Use a directed
edge to express that rule once, wherever the grant applies.

## 1. Draw the permitted directions

```mermaid
flowchart TD
  Manage[reports.manage] --> Edit[reports.edit]
  Manage --> Publish[reports.publish]
  Edit --> Read[reports.read]
```

Read each arrow as “also permits”. Management reaches read through edit.
Publishing has no outgoing arrow, so a publishing grant alone cannot read
a report. Names and shared prefixes add no edges.

## 2. Build the graph

Start with the [Reports fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt).
It defines Ana, `reports.manage` and `reports.read`. In this
[worked test](../../../tests/authorization-acceptance/guide_wbtest.mbt),
Ana manages North and edits Atlas.

```moonbit notest
let f = reports()
let edit = @auth.Entitlement::parse("reports.edit")
let publish = @auth.Entitlement::parse("reports.publish")
let policy = @auth.Policy::new(
  f.profile,
  f.revision,
  entitlements=[f.manage, edit, publish, f.read],
  implications=[(f.manage, edit), (f.manage, publish), (edit, f.read)],
  resources=[(f.north, None), (f.atlas, Some(f.north))],
  grants=[
    f.grant(f.north, f.manage),
    f.grant(f.atlas, edit, id="atlas-editor"),
  ],
)
let current = @auth.Authority::Current(policy)
```

The first item in each implication is the stronger entitlement. Register
both endpoints. [`Policy::new`](api:moonrockz/moon-lander-core/authorization#Policy.new)
rejects an unknown entitlement or a cycle before you can use the policy.

## 3. Check the limits

| Target | Operation | Result | Why |
| --- | --- | --- | --- |
| North | Read | Allow | Manage implies edit, which implies read |
| Atlas | Read | Allow | Edit implies read |
| Atlas | Publish | Deny | The North grant stops at North |
| Atlas | Manage | Deny | Edit does not imply manage |

The evaluator cannot take the operation from one grant and the project
from another. A single assignment must cover both.

## Next steps

[Extend one grant to child projects](resources.md) or
[test the policy boundaries](testing.md).
