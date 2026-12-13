---
title: Your first access check
summary: Give Ana access to Atlas and verify that a read of Beta still fails.
order: 2
---
# Your first access check

In this ten-minute tutorial, you will write one MoonBit test. It checks
two projects with the same caller, operation and clock. Only the target changes.

## Before you start

Use [MoonBit](../../getting-started/install.md) with `moon` on your path.
These steps use MoonBit 1.0.0-rc2 and Core 0.21.0. Run `moon version --all`
to check the compiler. Start outside any existing MoonBit workspace.

## 1. Create the Reports project

```shell
moon new reports --user acme
cd reports
moon add moonrockz/moon-lander-core@0.21.0
```

You should see `acme/reports` in `moon.mod` and the Core dependency at
`0.21.0`. Replace the contents of the root `moon.pkg` with this test import.

```text
import {
  "moonrockz/moon-lander-core/authorization" @auth,
} for "wbtest"
```

## 2. Give Ana one grant

Create `access_wbtest.mbt` beside `moon.pkg`. Copy this whole test.
The two resources belong to the same tenant. Only Atlas has a grant.

> [!IMPORTANT]
> This test supplies trusted facts directly. In an application, the host
> must verify the credential first. `from_verified` cannot check a signature.

```moonbit notest
///|
test "Ana can read Atlas but not Beta" {
  let issuer = @auth.Issuer::parse("https://issuer.invalid")
  let audience = @auth.Audience::parse("reports")
  let profile : @auth.Profile = { issuer, audience, }
  let ana : @auth.Principal = {
    issuer,
    subject: @auth.Subject::parse("ana"),
    kind: Person,
  }
  let access = profile.from_verified(
    actor=ana,
    audience~,
    start=10L,
    expiry=20L,
  )
  let read = @auth.Entitlement::parse("reports.read")
  let atlas : @auth.Resource = {
    tenant: @auth.Tenant::parse("North"),
    kind: @auth.ResourceKind::parse("project"),
    id: @auth.ResourceId::parse("Atlas"),
  }
  let beta = { ..atlas, id: @auth.ResourceId::parse("Beta"), }
  let grant = @auth.Grant::new(
    @auth.GrantId::parse("atlas-reader"),
    actor=ana,
    resource=atlas,
    entitlement=read,
  )
  let current = @auth.Authority::Current(
    @auth.Policy::new(
      profile,
      @auth.Revision::parse("r1"),
      entitlements=[read],
      resources=[(atlas, None), (beta, None)],
      grants=[grant],
    ),
  )
  fn check(project : @auth.Resource) -> @auth.Decision {
    current.decide(Verified(access), @auth.Request::new(read, project), now=15L)
  }
  check(atlas).require()
  assert_eq(check(beta).reason, NoCoveringGrant)
}
```

## 3. Run the check

```shell
moon test access_wbtest.mbt --target wasm
```

Expected output

```text
Total tests: 1, passed: 1, failed: 0.
```

| Request | What the test proves |
| --- | --- |
| Read Atlas | `require()` returns, so the handler may read the report. |
| Read Beta | The project exists, but Ana has no covering grant. |

## 4. Move the clock to expiry

Change `now=15L` to `now=20L` and run the same command. The first check
now raises `Forbidden(Expired)`. The test runner prints the error name
`Forbidden.Forbidden` and reports one failure. The check stops before
Beta. Restore `15L` and confirm that the test passes again.

## Next steps

- [Follow the decision](concepts.md) to see which inputs the host supplies.
- [Grant access to an organization](resources.md) to cover both projects.
- [Look up a refusal](troubleshooting.md) if your result differs.
