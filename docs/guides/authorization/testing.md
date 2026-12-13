---
title: Test an authorization policy
summary: Use a fixed clock and a counted effect to show exactly when a protected action can run.
order: 13
---
# Test an authorization policy

Start with the [first access check](first-check.md). Use trusted fixture
facts for policy tests. Run the real provider flow separately so that a
policy failure is easy to distinguish from a failed token check.

## 1. Test both sides of a time limit

The [Reports fixture](../../../tests/authorization-acceptance/policy_wbtest.mbt)
sets the start to 10 and expiry to 20. With a covering grant, check the
first and last valid seconds and the second on either side.

```moonbit notest
let f = reports()
let request = @auth.Request::new(f.read, f.atlas, scopes=[f.scope])
let exact = f.grant(f.north, f.manage)
let access = f.access()
assert_false(f.policy([exact]).decide(access, request, now=10L).allowed())
let policy = f.policy([{ ..exact, extent: Subtree, }])
for
  (now, expected) in [
    (9L, @auth.Reason::NotYetValid),
    (10L, GrantMatched),
    (19L, GrantMatched),
    (20L, Expired),
  ] {
  let d = policy.decide(access, request, now~)
  assert_true(d.reason == expected)
  assert_eq(d.allowed(), now >= 10L && now < 20L)
  assert_true(d.actor == Some(f.actor) && d.revision == Some(f.revision))
  assert_true(d.resource == f.atlas && d.entitlement == f.read)
  if d.allowed() {
    assert_true(d.grant == Some(exact.id))
  } else {
    assert_true(d.grant is None)
  }
}
```

The start is inclusive. Expiry is exclusive. Use explicit time so the
result does not depend on how fast the test runs.

## 2. Change one input per case

For these cases, replace the North subtree grant with an exact Atlas
read grant. Keep the scope requirement and use second 10. Reset the
fixture before each case. With the subtree grant, Beta would also match.

| Change from a valid Atlas read | Expected reason | Protected reads |
| --- | --- | ---: |
| None | `GrantMatched` | 1 |
| Keep the request unchanged and omit the scope from Ana's access | `InsufficientScope` | 0 |
| Request Beta in North | `NoCoveringGrant` | 0 |
| Remove the selected project from the policy and its grants | `UnknownTarget` | 0 |
| Have the access provider return `Unavailable` | `ProviderUnavailable` | 0 |
| Fail the authority lookup | `AuthorityUnavailable` | 0 |

Count reads inside the handler. A refusal returned after reading the
report would still fail this test. Also assert that a refusal has no grant ID.

## 3. Run the workspace scenarios

In a Moon-Lander checkout with the pinned tools, run each command from
the repository root.

```shell
moon test tests/authorization-acceptance --target wasm
moon test tests/authorization-acceptance --target wasm-gc
moon test tests/authorization-acceptance --target js
moon test tests/authorization-acceptance --target native
```

Expect a nonzero test count and zero failures on each target. Native
also exercises HTTP admission on a loopback server. Wasm GC uses the embedded
host and a virtual actor driver. The command refusal test can print
`Forbidden` while the test itself passes.

## Next steps

[Run the provider checks](providers.md) to exercise real signed responses.
[Reproduce a queued revocation](workers.md) to test delayed work.
