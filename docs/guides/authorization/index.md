---
title: Authorization
summary: Decide who can perform an operation on a resource, from the first command to a delayed job.
order: 1
---
# Authorization

Ana manages reports for Atlas. Can she read a report for Beta? Can the
Analysis Assistant read Atlas on her behalf after she revokes its grant?
These guides use the same Reports application to answer both questions.

## Start here

[Run your first access check](first-check.md) in about ten minutes. You need
MoonBit and the Core module. The tutorial uses a local test identity, so you
can try both projects without an account or a running server.

```mermaid
flowchart LR
  Host[Host verifies caller] --> Decide[Check access]
  Policy[Current grants] --> Decide
  Request[Operation and resource] --> Decide
  Decide -->|Allow| Read[Read Atlas]
  Decide -->|Deny or indeterminate| Stop[Stop before the read]
```

## Choose a task

The examples use the North organization and its Atlas and Beta projects.
After the tutorial, most snippets use `f = reports()` from the
[Reports fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt).
See [how to run the examples](testing.md) in a Moon-Lander checkout.

| I want to | Read |
| --- | --- |
| Understand a decision | [How authorization works](concepts.md) |
| Map a group to a role or require a scope | [Roles, scopes and entitlements](roles.md) |
| Let managers read reports | [Entitlement hierarchies](entitlements.md) |
| Cover projects in an organization | [Resource inheritance](resources.md) |
| Separate sign-in from API access | [OAuth 2.0 and OpenID Connect](oauth.md) |
| Run a provider against a test issuer | [Integrate an identity provider](providers.md) |
| Guard a CLI, a host or a mediator request | [Protect commands and requests](commands.md) |
| Check a connection, call or stream | [Protect a SignalR hub](signalr.md) |
| Recheck a job after a restart | [Workers and delegation](workers.md) |
| Explain which grant matched | [Audit a decision](audit.md) |
| Prove that a refusal stops work | [Test a policy](testing.md) |
| Adapt a short example | [Authorization recipes](recipes.md) |
| Diagnose an unexpected result | [Troubleshooting](troubleshooting.md) |

## Next steps

The [package example](../../../pkgs/core/authorization/README.mbt.md) combines
a scoped read with an inherited grant. Use the [API reference](api:moonrockz/moon-lander-core/authorization)
to look up the types. The package runs on `wasm`, `wasm-gc`, `js` and `native`.
