---
title: Roles, scopes and entitlements
summary: Map verified facts to conditions on an application grant and require the scopes an API needs.
order: 4
---
# Roles, scopes and entitlements

The Reports API receives a group named `team` and the scope `reports.read`.
Ana still needs an assignment for Atlas. This guide shows where each fact
belongs when you build the policy.

## Choose what each value controls

| Value | Question | Example |
| --- | --- | --- |
| Scope | Does the access evidence cover the API request? | Require `reports.read` |
| Role | Does the caller have a named responsibility? | `HasRole(reader)` |
| Group | Is the caller a member of a named group? | `InGroup(team)` |
| Entitlement | Which operation does the grant cover? | A grant for `reports.read` |
| Entitlement claim | Does the provider attest to a required fact? | `Holds(mapped)` |
| Grant | Who may do what, where and under which condition? | Ana can read Atlas if she has the reader role |

## 1. Map the verified facts

Bind the mapping to a configured issuer and API audience. Pass string arrays
for roles, groups and entitlements to [`Profile::from_verified`](api:moonrockz/moon-lander-core/authorization#Profile.from_verified).
Pass scopes as a space-separated string. An absent optional claim contributes
no facts. Reject malformed input.

## 2. Require the reader role

In the [Reports test fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt),
`f` holds Ana, Atlas and the configured profile. Ana belongs to `team`.
The test adds a role condition to her exact Atlas grant.

```moonbit notest
let role = @auth.Role::parse("reader")
let group = @auth.Group::parse("team")
let grant = f.grant(f.atlas, f.read, requires=HasRole(role))
let request = @auth.Request::new(f.read, f.atlas)
```

Set `group_roles` on `Policy::new` to include the pair `(group, role)`.
The read now succeeds. Remove that pair and the same read returns
`NoCoveringGrant` because Ana lacks a direct reader role.

## 3. Restrict the request

```moonbit notest
let request = @auth.Request::new(f.read, f.atlas, scopes=[f.scope])
```

Every listed scope must be present. A missing one gives `InsufficientScope`.
A matching scope alone leaves a caller with no grants at `NoCoveringGrant`.

> [!TIP]
> A grant accepts one optional requirement. To give a role several operations,
> create one assignment per operation or define explicit implications.

## Next steps

[Define entitlement implications](entitlements.md) or
[try the group mapping recipe](recipes.md).
