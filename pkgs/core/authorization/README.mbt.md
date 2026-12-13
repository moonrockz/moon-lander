# Authorization

Import `moonrockz/moon-lander-core/authorization` as `@auth`. A host verifies
the evidence, resolves an application operation and target, and loads the current
policy. The decision is synchronous and performs no I/O.

Start with [your first access check](../../../docs/guides/authorization/first-check.md)
or explore [the authorization boundaries](../../../docs/design/authorization.md).

## A Reports API read

The example uses a deterministic provider for tests. Its input is a trusted
fixture. Only a provider that has already authenticated the credential may call
`from_verified` in an application. That function parses the configured facts
and checks the access profile. It cannot verify a signature.

```mbt check
///|
test "an Atlas read needs a current grant and the reports scope" {
  let issuer = @auth.Issuer::parse("https://issuer.invalid")
  let audience = @auth.Audience::parse("reports")
  let profile : @auth.Profile = { issuer, audience, }
  let ana : @auth.Principal = {
    issuer,
    subject: @auth.Subject::parse("ana"),
    kind: Person,
  }
  let tenant = @auth.Tenant::parse("North")
  let north : @auth.Resource = {
    tenant,
    kind: @auth.ResourceKind::parse("org"),
    id: @auth.ResourceId::parse("North"),
  }
  let atlas : @auth.Resource = {
    tenant,
    kind: @auth.ResourceKind::parse("project"),
    id: @auth.ResourceId::parse("Atlas"),
  }
  let read = @auth.Entitlement::parse("reports.read")
  let manage = @auth.Entitlement::parse("reports.manage")
  let request = @auth.Request::new(read, atlas, scopes=[
    @auth.Scope::parse("reports"),
  ])
  let access = profile.from_verified(
    actor=ana,
    audience~,
    start=10L,
    expiry=20L,
    roles=["manager"],
    scope="reports",
  )
  let direct = @auth.Grant::new(
    @auth.GrantId::parse("local"),
    actor=ana,
    resource=atlas,
    entitlement=read,
  )
  let inherited = @auth.Grant::new(
    @auth.GrantId::parse("district"),
    actor=ana,
    resource=north,
    extent=Subtree,
    entitlement=manage,
    requires=HasRole(@auth.Role::parse("manager")),
  )
  let mut reads = 0
  for grant in [direct, inherited] {
    let current = @auth.Authority::Current(
      @auth.Policy::new(
        profile,
        @auth.Revision::parse(grant.id.text()),
        entitlements=[manage, read],
        resources=[(north, None), (atlas, Some(north))],
        implications=[(manage, read)],
        grants=[grant],
      ),
    )
    fn handler(now : Int64) -> Unit raise @auth.Forbidden {
      current.decide(Verified(access), request, now~).require()
      reads += 1
    }
    handler(19L)
    assert_true(
      try {
        handler(20L)
        false
      } catch {
        @auth.Forbidden(Expired) => true
        _ => false
      },
    )
  }
  assert_eq(reads, 2)
}
```

An exact North grant stops at North. The second assignment above requires
both the explicit North-to-Atlas parent link and the manage-to-read edge.
Role, group and entitlement conditions match exact values from the selected
issuer and audience. Pass explicit (group, role) pairs in `group_roles` to
let a verified group satisfy a role condition. Expand a role into one
assignment per permission when building the snapshot. A scope can restrict
a request. It cannot create a grant.

## Trust and audit

Bind each provider instance to one host transaction. A sign-in provider returns
`Verification[Identity]`. The API independently asks its access provider for
`Verification[Access]`. Pass the host clock in Unix seconds and a configured
profile. Keep credentials and raw claims within the adapter. For asynchronous
verification, await the host first and pass its result to the same decision.

Use a verified workload identity for a service or agent and record the person
delegating authority in `grantor`. Their own rights do not transfer. The app
owns revocation, consent, approval, audit storage and the trusted resource map.
Queue the requested work and resolve authority afresh on dispatch and restart.

Read `outcome()` and `reason` for the result. Only `allowed()` permits work.
An unavailable provider or policy lookup gives `Indeterminate`.

| Decision evidence | When available |
| --- | --- |
| Operation and target | Always |
| Actor | The host supplied verified access |
| Revision | The application loaded a policy |
| Grant ID | A grant matched. Overlapping matches select the lexically first ID. |
| Grantor | The matching grant records delegation |

The decision carries no raw token, claim list or resource body. Keep
identifiers opaque and [restrict access to the audit log](../../../docs/guides/authorization/audit.md).

See the [provider fixture](../../../tests/authorization-provider/README.md)
and [integration examples](../../../tests/authorization-acceptance/README.md).
