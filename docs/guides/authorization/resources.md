---
title: Resource inheritance
summary: Choose whether an organization grant covers its projects and verify the tenant boundary.
order: 6
---
# Resource inheritance

The Reports application has two projects in North. Ana needs access to
both. Decide whether future projects should receive the same access
before you choose the extent of her grant.

## 1. Record the parent links

```mermaid
flowchart TD
  North[North organization] --> Atlas[Atlas project]
  North --> Beta[Beta project]
  Other[Atlas project in South]
```

For each resource, supply a pair of the resource and its optional parent
to `Policy::new`. Register roots with `None`. A resource key includes
the tenant, kind and ID. Two projects named Atlas can have different keys.

Resolve the parent from the application directory. The policy rejects
duplicate resources, unknown parents, cycles and cross-tenant links.

## 2. Choose the grant extent

| Grant | North | Atlas in North | Beta in North | Atlas in South |
| --- | --- | --- | --- | --- |
| Exact North | Yes | No | No | No |
| Subtree North | Yes | Yes | Yes | No |
| Exact Atlas in North | No | Yes | No | No |

The [table test](../../../tests/authorization-acceptance/guide_wbtest.mbt)
checks `reports.read` for Ana on all four targets in each row.
`Exact` is the default. `Subtree` includes the named resource and all
its registered descendants, including new children in a later policy.

## 3. Change one input at a time

In the [Reports fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt),
`f.policy` registers Atlas and Beta under North. The other Atlas is a
separate root in South. The caller has the required scope.

```moonbit notest
let f = reports()
let caller = f.access()
let exact = f.grant(f.north, f.read)
let subtree = { ..exact, extent: Subtree, }
let project = f.grant(f.atlas, f.read)
fn reads(grant : @auth.Grant) -> Array[@auth.Reason] raise {
  let policy = f.policy([grant])
  [f.north, f.atlas, f.sibling, f.south].map(target => {
    let request = @auth.Request::new(f.read, target, scopes=[f.scope])
    policy.decide(caller, request, now=10L).reason
  })
}
```

Compare `reads(exact)`, `reads(subtree)` and `reads(project)` in table order.
Each yes gives `GrantMatched`. Each no gives `NoCoveringGrant` because
all four resources are registered.

> [!WARNING]
> If only Atlas and Beta should be readable, grant each project separately.
> A North subtree grant would also cover a third project added tomorrow.

## Next steps

[Check the entitlement graph](entitlements.md) or
[inspect which grant matched](audit.md).
