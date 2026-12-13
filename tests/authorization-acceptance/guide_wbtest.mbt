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

///|
test "a North subtree covers both projects but never Atlas in South" {
  let f = reports()
  let caller = f.access()
  let exact = f.grant(f.north, f.read)
  let subtree = { ..exact, extent: Subtree, }
  let project = f.grant(f.atlas, f.read)
  fn reads(grant : @auth.Grant) -> Array[@auth.Reason] raise {
    let policy = f.policy([grant])
    [f.north, f.atlas, f.sibling, f.south].map(target => {
      let request = @auth.Request::new(f.read, target, scopes=[f.scope])
      policy.decide(caller, request, now=10L).reason
    })
  }
  assert_eq(reads(exact), [
    GrantMatched,
    NoCoveringGrant,
    NoCoveringGrant,
    NoCoveringGrant,
  ])
  assert_eq(reads(subtree), [
    GrantMatched,
    GrantMatched,
    GrantMatched,
    NoCoveringGrant,
  ])
  assert_eq(reads(project), [
    NoCoveringGrant,
    GrantMatched,
    NoCoveringGrant,
    NoCoveringGrant,
  ])
}

///|
test "one grant must cover both the operation and the project" {
  let f = reports()
  let edit = @auth.Entitlement::parse("reports.edit")
  let publish = @auth.Entitlement::parse("reports.publish")
  let policy = @auth.Policy::new(
    f.profile,
    f.revision,
    entitlements=[f.manage, edit, publish, f.read],
    implications=[(f.manage, edit), (f.manage, publish), (edit, f.read)],
    resources=[(f.north, None), (f.atlas, Some(f.north))],
    grants=[
      f.grant(f.north, f.manage),
      f.grant(f.atlas, edit, id="atlas-editor"),
    ],
  )
  let current = @auth.Authority::Current(policy)
  let caller = f.access()
  let read = @auth.Request::new(f.read, f.atlas)
  let release = @auth.Request::new(publish, f.atlas)
  assert_true(current.decide(caller, read, now=10L).allowed())
  assert_eq(current.decide(caller, release, now=10L).reason, NoCoveringGrant)
  let manage = @auth.Request::new(f.manage, f.atlas)
  assert_false(current.decide(caller, manage, now=10L).allowed())
  let read_org = @auth.Request::new(f.read, f.north)
  assert_true(current.decide(caller, read_org, now=10L).allowed())
}

///|
test "the analysis assistant has its own grant and audit evidence" {
  let f = reports()
  let agent : @auth.Principal = {
    issuer: f.profile.issuer,
    subject: @auth.Subject::parse("analysis-assistant"),
    kind: Agent,
  }
  let grant = @auth.Grant::new(
    @auth.GrantId::parse("assistant-read"),
    actor=agent,
    grantor=f.actor,
    resource=f.atlas,
    entitlement=f.read,
  )
  let caller = f.access(actor=agent)
  let current = f.policy([grant])
  let request = @auth.Request::new(f.read, f.atlas)
  let decision = current.decide(caller, request, now=10L)
  assert_eq(decision.reason, GrantMatched)
  assert_true(decision.actor == Some(agent))
  assert_true(decision.grantor == Some(f.actor))
  assert_true(decision.grant == Some(grant.id))
  assert_true(decision.revision == Some(f.revision))
  let other = @auth.Request::new(f.read, f.sibling)
  assert_false(current.decide(caller, other, now=10L).allowed())
  assert_false(current.decide(f.access(), request, now=10L).allowed())
}

///|
fn check_read(
  provider : &@auth.AccessProvider,
  profile : @auth.Profile,
  current : @auth.Authority,
  request : @auth.Request,
  now : Int64,
) -> @auth.Decision {
  let caller = provider.verify(profile, now)
  current.decide(caller, request, now~)
}

///|
priv struct TestProvider {
  result : @auth.Verification[@auth.Access]
}

///|
impl @auth.AccessProvider for TestProvider with fn verify(self, _, _) {
  self.result
}

///|
test "the provider supplies evidence and the current grant decides access" {
  let f = reports()
  let request = @auth.Request::new(f.read, f.atlas)
  let current = f.policy([f.grant(f.atlas, f.read)])
  let verified : TestProvider = { result: f.access(), }
  let offline : TestProvider = { result: Unavailable, }
  assert_true(check_read(verified, f.profile, current, request, 10L).allowed())
  assert_eq(
    check_read(verified, f.profile, f.policy([]), request, 10L).reason,
    NoCoveringGrant,
  )
  assert_eq(
    check_read(offline, f.profile, current, request, 10L).outcome(),
    Indeterminate,
  )
}

///|
fn log_unmatched_grant(logger : &@logging.Logger, d : @auth.Decision) -> Unit {
  guard d.reason == NoCoveringGrant else { return }
  logger.info("NoCoveringGrant for {Operation} on {Tenant}/{Kind}/{Resource}", [
    Json(d.entitlement.text()),
    Json(d.resource.tenant.text()),
    Json(d.resource.kind.text()),
    Json(d.resource.id.text()),
  ])
}

///|
test "a missing grant event records only the operation and resource key" {
  let f = reports()
  let logger = @logging.MemoryLogger::new()
  let request = @auth.Request::new(f.read, f.atlas)
  let caller = f.access()
  let current = f.policy([f.grant(f.atlas, f.read)])
  log_unmatched_grant(logger, current.decide(caller, request, now=10L))
  log_unmatched_grant(logger, current.decide(Unavailable, request, now=10L))
  assert_eq(logger.events().length(), 0)
  let revoked = f.policy([]).decide(caller, request, now=10L)
  log_unmatched_grant(logger, revoked)
  assert_eq(logger.events().length(), 1)
  let event = logger.events()[0]
  assert_eq(event.properties(), [
    ("Operation", "reports.read"),
    ("Tenant", "North"),
    ("Kind", "project"),
    ("Resource", "Atlas"),
  ])
  assert_eq(
    event.message(),
    "NoCoveringGrant for reports.read on North/project/Atlas",
  )
}
