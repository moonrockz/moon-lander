## Why

A SignalR hub can check a caller's claims, but a mediator handler cannot reuse that check without application code. For example, a grant to manage reports in one organization can permit a read in one of its projects, but the same grant must give no access in another organization.

## What Changes

- Add an optional package in the existing core module. Give it immutable types for callers, scopes, roles, entitlements, resources, and grants.
- Let the host supply a provider for OAuth 2.0 access tokens and a separate provider for OpenID Connect sign-in. Map verified facts to application grants with explicit rules for each issuer and audience.
- Model two independent relations. One entitlement can imply another. A grant on an organization can apply to its projects when the grant permits it.
- Distinguish the person, service, or agent that acts from the authority that issued the grant. Recheck current grants when queued work runs. Return a stable reason and safe evidence for an application audit.
- Give applications one decision function and examples for mediator requests, SignalR calls, host commands, and actor messages. Keep the existing behavior of applications that do not select a policy.
- Require host-backed OpenID Connect sign-in and OAuth 2.0 API authorization on all four targets (`wasm`, `wasm-gc`, `js` and `native`). The host supplies secure randomness, HTTP and time.
- Use a deterministic provider for unit tests. Before selecting a sign-in library, run its complete flow against a test issuer on each of the four targets and verify the same API access decisions and failure outcomes.

## Capabilities

### New Capabilities

- `authorization`: Map trusted identities and grants to access decisions for a specific operation and resource.

### Modified Capabilities

None. The examples use existing extension points.

## Impact

Add `moonrockz/moon-lander-core/authorization`, public interface files, tests, and guides. Keep the existing module graph and publication list. The host owns network calls, key management, and credentials. The core package has no protocol library dependency.

## Out of scope

A built-in OAuth server or client, a new JWT implementation, a production identity adapter, login screens, account storage, and automatic enforcement on existing applications. Tool and dependency updates are separate from this change.
