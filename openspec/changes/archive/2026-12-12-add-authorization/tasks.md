# Tasks

Epic: lander-sil

## 1. Verify the provider boundary in an isolated consumer

Bead: lander-sil.1

- [x] 1.1 Compare a deterministic provider and MoonCred 0.9.0 in an isolated consumer. Record the resolved graph, target results, and verification decisions for public issuer fixtures. Verify that no new dependency appears in the framework manifests.
- [x] 1.2 Exercise verified JWT access, simulated active and inactive introspection, sign-in only, wrong issuer, wrong audience, expiry, key rotation and unavailable keys. Verify that only valid access evidence reaches the protected operation.
- [x] 1.3 Build an isolated sign-in consumer with host-supplied secure randomness, HTTP and time. Verify that `wasm`, `wasm-gc`, `js` and `native` can each load the provider. Keep target-specific defaults out of the portable package graph.
- [x] 1.4 Before choosing a sign-in library, run its authorization code flow with PKCE against the same test issuer on `wasm`, `wasm-gc`, `js` and `native`. Verify the callback, code exchange and signed identity. Check that separate API token verification and the Atlas grant permit the read, and that a wrong audience or missing grant stops it.
- [x] 1.5 On each of the four targets, test invalid state, signature, issuer, audience, nonce and expiry separately. Withhold each required host capability in turn. Assert refusal for invalid responses and unavailable for missing capabilities, with no identity or protected effect in either case.
- [x] 1.6 Record host, library version, test counts and outcomes for each target in the provider guide. Verify that another developer can repeat the flow without external credentials. Reject missing targets, compile-only results, skipped cases, zero tests and simulated provider success as evidence for selection. Leave selection open if no candidate passes on all four targets.

## 2. Model verified callers and explicit grants

Bead: lander-sil.2

- [x] 2.1 Add the core authorization package and distinct provider success and failure types. Test issuer, subject, caller kind, audience, scope, role and entitlement parsing at valid and invalid boundaries. Verify that a sign-in result cannot supply delegated access.
- [x] 2.2 Map verified facts through an issuer and audience profile to direct and role grants. Test malformed claims, unmapped values, duplicate assignments and isolation between callers. Verify that no diagnostic contains credentials or raw claims.
- [x] 2.3 Add the deterministic provider and a runnable package guide. Exercise an exact grant with one required scope and one resource. Check that refusal stops the handler. Verify the generated public interface and run the examples on all four targets.
- [x] 2.4 Model people, services, agents and separate grantors. Test a delegated grant without an interactive session. Verify that neither an event nor a grantor's other rights authorize the actor. Document the boundary between application grants and delegated API scopes.
- [x] 2.5 Run the IDP-2 test issuer scenarios through the public provider contract on `wasm`, `wasm-gc`, `js` and `native`. Verify the same identities, access decisions and failure outcomes on all four targets. Document how each host supplies the required capabilities.

## 3. Evaluate both hierarchies

Bead: lander-sil.3

- [x] 3.1 Add the immutable implication graph and resource forest. Test unknown endpoints, cycles, multiple parents, duplicate resources and cross-tenant links. Verify that invalid construction yields no usable partial snapshot.
- [x] 3.2 Implement the decision with explicit time, policy and target. Use seeded property tests for transitivity, order independence, exact grants, subtree grants, tenant isolation, and the rule that one grant must cover both dimensions. Test expiry immediately before and at the limit.
- [x] 3.3 Extend the guide with North and Atlas. Verify the worked decisions and the refusal reasons in a four-target public acceptance suite. Check the public interface and reject a target run with zero tests.
- [x] 3.4 Return stable reason codes and safe evidence for allow, deny and indeterminate outcomes. Test missing authority, evidence redaction and distinct actor and grantor references. Document the evidence available for each outcome.

## 4. Demonstrate checks before protected work

Bead: lander-sil.4

- [x] 4.1 Exercise one policy through synchronous and asynchronous mediator middleware, a host command and an actor. Test that a refusal prevents reads and writes and that queued work sees a removed grant. Run the examples on each supported target.
- [x] 4.2 Exercise SignalR connection admission, a method and a stream. Verify the existing 401 and 403 outcomes, the resource check after decoding, expiry during a stream, and refusal before a protected effect. Test the existing path with no added check.
- [x] 4.3 Document how to install and roll back each check. Run the shared acceptance scenarios and the applicable SignalR checks. Verify that the module graph, publication list and existing transport APIs are unchanged.
- [x] 4.4 Use the JOB-1 cases in a consumer fixture. Check the same operation from UI and CLI command paths and an unattended worker. Grant, queue, revoke, restart and dispatch an older workflow. Assert zero effects and a safe reason. Test separate operation rights, sibling projects and observation without disclosure. Document which decisions the application owns.
- [x] 4.5 Verify the full change with strict OpenSpec validation, formatting, the workspace gate and the applicable area checks. Record the test counts and host systems.

## Verification on 12 December 2026

The full `mise run check` passed on Ubuntu 26.04 ARM64 in WSL 2. The workspace
passed 2,648 tests on wasm, 2,081 on wasm-gc, 2,658 on js and 2,876 on native.
All 49 task scripts, all four builds and all 150 browser tests passed.
The separate SignalR checks passed all 24 pairs, the signal cases and the smoke
tests.

On both Windows ARM64 and WSL, `mise run check:authorization` passed eight
isolated provider tests and ten loopback HTTP scenarios per target. The
consumer used `ryota0624/oauth2` 0.2.3 for the code flow with S256 PKCE and
MoonCred 0.9.0 for separate ID and access token verification. The same issuer
served all four targets in each run. Only a verified Reports token and a
matching grant allowed the Atlas read. The provider guide in
`tests/authorization-provider/README.md` records the host inputs, failure cases
and dependency graph. Production provider selection remains open.

Windows WebKit still fails 14 cases on storage and cookie omission. Track
those failures in `lander-8dj`. Use WSL locally and the existing Linux image
in CI.

## Workflow follow-up

- Follow the repository review and archive process. Close the stories and epic after merge. Follow the Windows restriction on remote tracker synchronization.
