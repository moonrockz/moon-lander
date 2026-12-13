---
title: How authorization works
summary: Follow a Reports request from verified access to a decision about one project.
order: 3
---
# How authorization works

Ana can sign in and still have no access to Atlas. The Reports API must
identify the caller, resolve the requested project and find a grant that
covers the read. The application decides where to enforce that result.

## Read the question

**May Ana read reports in Atlas now?** Each part of the question supplies
one input to [`Authority::decide`](api:moonrockz/moon-lander-core/authorization#Authority.decide).

| Input | Reports example | Source |
| --- | --- | --- |
| Principal | Ana, a person | Verified issuer, subject and kind |
| Operation | `reports.read` | The handler for this operation |
| Resource | North / project / Atlas | A trusted project lookup |
| Access | Reports audience and verified facts | Host access provider |
| Authority | Policy revision `r1` | Current application grants |
| Time | Second 15 in the test | Host clock in Unix seconds |

## Follow the decision

```mermaid
flowchart TD
  A[Verified access] --> B[Check profile and time]
  B --> C[Find operation and resource]
  C --> D[Check every required scope]
  D --> E[Find one covering grant]
  E --> F[Allow the read]
```

This is the successful path. A missing credential stops it at the start.
A missing grant stops it at the end. The decision function performs no I/O.
Load its inputs before calling it.

| Outcome | Meaning | Action |
| --- | --- | --- |
| `Allow` | A current grant matched | Perform this operation on this resource |
| `Deny` | A required condition failed | Stop and inspect the reason |
| `Indeterminate` | A provider or authority lookup failed | Stop and recover the dependency before a fresh check |

## Choose an enforcement point

Call `require()` when the handler can propagate a typed `Forbidden` error.
Use `allowed()` when the code must branch explicitly. A background worker
also needs a fresh decision after a delay. An earlier success cannot
authorize a later read.

## Next steps

[Choose the right policy input](roles.md) or see
[which work belongs to the host](../../design/authorization.md).
