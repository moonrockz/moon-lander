///|
fn main raise {
  assert_eq(
    @library.AppName::parse("registry-probe").to_string(),
    "registry-probe",
  )
  check_dispatch()
  println("ok")
}

///|
// A queued request must use current grants from the installed core package.
fn check_dispatch() -> Unit raise {
  let profile : @auth.Profile = {
    issuer: @auth.Issuer::parse("https://issuer.invalid"),
    audience: @auth.Audience::parse("jobs"),
  }
  let actor : @auth.Principal = {
    issuer: profile.issuer,
    subject: @auth.Subject::parse("worker"),
    kind: Service,
  }
  let access = profile.from_verified(
    actor~,
    audience=profile.audience,
    start=10L,
    expiry=20L,
  )
  let resource : @auth.Resource = {
    tenant: @auth.Tenant::parse("North"),
    kind: @auth.ResourceKind::parse("project"),
    id: @auth.ResourceId::parse("Atlas"),
  }
  let entitlement = @auth.Entitlement::parse("jobs.dispatch")
  let request = @auth.Request::new(entitlement, resource)
  let grant = @auth.Grant::new(
    @auth.GrantId::parse("dispatch"),
    actor~,
    resource~,
    entitlement~,
  )
  fn current(
    revision : String,
    grants : ArrayView[@auth.Grant],
  ) -> @auth.Authority raise {
    Current(
      @auth.Policy::new(
        profile,
        @auth.Revision::parse(revision),
        entitlements=[entitlement],
        resources=[(resource, None)],
        grants~,
      ),
    )
  }
  current("v1", [grant]).decide(Verified(access), request, now=10L).require()
  let dispatch = current("v2", []).decide(Verified(access), request, now=11L)
  assert_false(dispatch.allowed())
  assert_true(dispatch.reason == NoCoveringGrant)
}
