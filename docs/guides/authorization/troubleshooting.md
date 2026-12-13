---
title: Troubleshoot authorization
summary: Use a decision reason to find the failed check or explain why a request succeeded.
order: 15
---
# Troubleshoot authorization

Start with the original decision in a restricted [audit record](audit.md).
Inspect its `reason` before changing a grant. The evaluator returns the
first failed check. A second problem may become visible after you fix it.

## Why did the operation stop?

| Reason | Check | Verify the fix |
| --- | --- | --- |
| `MissingCredential` | Did the host receive a credential? | Repeat with the intended caller |
| `RejectedCredential` | Did the provider reject the evidence? | Obtain fresh evidence and verify it with the configured provider |
| `ProviderUnavailable` | Are required host inputs or verification keys unavailable? | Restore the dependency and repeat verification |
| `NoPolicy` | Is a policy configured for this operation? | Load the intended snapshot and check its revision |
| `AuthorityUnavailable` | Did the policy lookup fail? | Restore the store and load current grants |
| `ProfileMismatch` | Do the verified issuer and audience match the policy? | Use access issued for the intended API |
| `NotYetValid` | Is the host clock before the start? | Compare Unix seconds with the start time |
| `Expired` | Has the clock reached expiry? | Obtain fresh access and check its validity |
| `UnknownOperation` | Did you register the requested entitlement? | Match its exact name to the policy |
| `UnknownTarget` | Are tenant, kind and resource ID correct? | Resolve the resource in the trusted directory |
| `InsufficientScope` | Does the caller have every requested scope? | Check a token issued with the required scopes |
| `NoCoveringGrant` | Does one grant cover actor, operation, target and condition? | Test an exact grant, then check both hierarchies |

`ProviderUnavailable` and `AuthorityUnavailable` give `Indeterminate`.
The other reasons above give `Deny`. In both cases stop the operation.
Only `GrantMatched` gives `Allow`.

## Why was access granted?

1. Find the recorded grant ID and policy revision. A different grant may
   match after you remove the first one.
2. Trace [implications](entitlements.md) from the granted operation to the
   requested one. Check intermediate steps.
3. Follow the target's [parent links](resources.md). Look for a `Subtree`
   grant on any ancestor and an explicit group-to-role mapping.
4. Repeat the request against the current policy. If it now fails but
   the effect still ran, check for an unguarded handler or a stale decision.

## Why did claim mapping fail?

[`Profile::from_verified`](roles.md) raises a mapping error before it
can return access. Check the configured [provider](providers.md) first.

| Mapping error | Correction |
| --- | --- |
| `WrongProfile` | Match the actor's issuer and API audience to the configured profile |
| `InvalidInterval` | Use Unix seconds and check that the start precedes expiry |
| `InvalidClaim` | Check the named field. Roles, groups and entitlements need arrays of strings. Scopes need one space-separated string. |

## Why did policy construction fail?

| Policy error | Correction |
| --- | --- |
| `EntitlementCycle` or `ResourceCycle` | Remove the edge that leads back to its starting point |
| `UnknownEntitlement` or `UnknownResource` | Register both endpoints and every grant target |
| `DuplicateResource` or `DuplicateGrant` | Give each resource one entry and each grant a unique ID |
| `CrossTenant` | Keep parent and child in the same tenant |
| `WrongIssuer` | Use a grant actor from the configured issuer |

## Next steps

[Reproduce the failure with a fixed clock](testing.md) or look up
[`Reason`](api:moonrockz/moon-lander-core/authorization#Reason).
