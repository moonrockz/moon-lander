---
title: Authorization boundaries
summary: See how a host verifies evidence, an application supplies policy and Core evaluates a request.
order: 3
---
# Authorization boundaries

A report can be opened by a command, streamed from a hub or generated
overnight. All three paths can ask the same question of Core. The code
that knows the caller and owns the data decides when to ask it.

## One decision across four targets

```layers
Host | Verify identity and API access, supply transport and Unix time
Application | Resolve the target, load the current grants and choose the operation
Core | Evaluate one typed request against one policy snapshot
Handler | Enforce the result before the protected operation
```

The [authorization package](../../pkgs/core/authorization/README.mbt.md)
depends only on MoonBit core. The synchronous decision needs no network,
clock access or storage. A host can perform asynchronous verification first
and pass the typed result to the same function on all four targets.

## Why two provider contracts?

| Contract | Responsibility | Boundary |
| --- | --- | --- |
| `SignInProvider` | Complete one sign-in transaction | Returns an identity for the client |
| `AccessProvider` | Verify API or workload evidence | Returns access for the configured profile |
| `Authority::decide` | Evaluate the caller and current policy | Returns an outcome and safe references |

The separation lets applications change protocol libraries without changing
the permission graph. It also prevents a sign-in identity from being passed
directly where the evaluator expects verified API access.

## Where authority ends

A policy snapshot contains grants, role mappings, entitlement implications
and resource parents. The application chooses the revision and supplies a
new snapshot when those inputs change. Core cannot detect that a stored
snapshot is stale.

- A host command checks before its first protected effect.
- A hub checks the decoded target and repeats the check for a long stream.
- A worker authenticates at dispatch and reads current policy after a restart.

The application owns approval records, revocation, storage and any transaction
that must keep a check and an effect atomic. Installing Core alone adds no
middleware to existing handlers.

## Next steps

[Run the first access check](../guides/authorization/first-check.md) or
[choose an integration guide](../guides/authorization/index.md).
