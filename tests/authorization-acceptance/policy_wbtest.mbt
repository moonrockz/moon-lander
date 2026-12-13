///|
test "a group can select a role only through the current profile mapping" {
  let f = reports()
  let access = f.access()
  let role = @auth.Role::parse("reader")
  let group = @auth.Group::parse("team")
  let grant = f.grant(f.atlas, f.read, requires=HasRole(role))
  let request = @auth.Request::new(f.read, f.atlas)
  let mapping = [(group, role), (group, role)]
  let active = @auth.Authority::Current(
    @auth.Policy::new(
      f.profile,
      f.revision,
      entitlements=[f.read],
      resources=[(f.atlas, None)],
      grants=[grant],
      group_roles=mapping[:],
    ),
  )
  mapping.clear()
  assert_true(active.decide(access, request, now=10L).allowed())
  assert_false(f.policy([grant]).decide(access, request, now=10L).allowed())
}

///|
priv struct Reports {
  profile : @auth.Profile
  actor : @auth.Principal
  north : @auth.Resource
  atlas : @auth.Resource
  sibling : @auth.Resource
  south : @auth.Resource
  read : @auth.Entitlement
  manage : @auth.Entitlement
  scope : @auth.Scope
  revision : @auth.Revision
}

///|
fn reports() -> Reports raise {
  let issuer = @auth.Issuer::parse("issuer")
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
  {
    profile: { issuer, audience: @auth.Audience::parse("reports"), },
    actor: { issuer, subject: @auth.Subject::parse("ana"), kind: Person, },
    north,
    atlas,
    sibling: { ..atlas, id: @auth.ResourceId::parse("Beta"), },
    south: { ..atlas, tenant: @auth.Tenant::parse("South"), },
    read: @auth.Entitlement::parse("reports.read"),
    manage: @auth.Entitlement::parse("reports.manage"),
    scope: @auth.Scope::parse("reports.read"),
    revision: @auth.Revision::parse("r1"),
  }
}

///|
fn Reports::access(
  self : Reports,
  actor? : @auth.Principal,
) -> @auth.Verification[@auth.Access] raise {
  Verified(
    self.profile.from_verified(
      actor=actor.unwrap_or(self.actor),
      audience=self.profile.audience,
      start=10L,
      expiry=20L,
      scope="reports.read other",
      roles=["manager", "manager"],
      groups=["team"],
      entitlements=["mapped"],
    ),
  )
}

///|
fn Reports::grant(
  self : Reports,
  resource : @auth.Resource,
  entitlement : @auth.Entitlement,
  id~ : String = "a",
  extent~ : @auth.Extent = Exact,
  requires? : @auth.Requirement,
) -> @auth.Grant raise {
  @auth.Grant::new(
    @auth.GrantId::parse(id),
    actor=self.actor,
    resource~,
    entitlement~,
    extent~,
    requires?,
  )
}

///|
fn Reports::policy(
  self : Reports,
  grants : ArrayView[@auth.Grant],
  revision? : @auth.Revision,
) -> @auth.Authority raise {
  Current(
    @auth.Policy::new(
      self.profile,
      revision.unwrap_or(self.revision),
      entitlements=[self.read, self.manage],
      implications=[(self.manage, self.read)],
      resources=[
        (self.atlas, Some(self.north)),
        (self.north, None),
        (self.sibling, Some(self.north)),
        (self.south, None),
      ],
      grants~,
    ),
  )
}

///|
test "North to Atlas requires explicit descent, scopes and a current verified caller" {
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
  let restricted = @auth.Request::new(f.read, f.atlas, scopes=[
    f.scope,
    @auth.Scope::parse("more"),
  ])
  assert_true(
    policy.decide(access, restricted, now=10L).reason == InsufficientScope,
  )
  let no_scopes = f.profile.from_verified(
    actor=f.actor,
    audience=f.profile.audience,
    start=10L,
    expiry=20L,
  )
  assert_true(
    policy.decide(Verified(no_scopes), request, now=10L).reason ==
    InsufficientScope,
  )
  for kind in [@auth.Kind::Service, Agent] {
    assert_false(
      policy
      .decide(f.access(actor={ ..f.actor, kind, }), request, now=10L)
      .allowed(),
    )
  }
  for
    profile in [
      { ..f.profile, issuer: @auth.Issuer::parse("elsewhere"), },
      { ..f.profile, audience: @auth.Audience::parse("elsewhere"), },
    ] {
    let foreign = profile.from_verified(
      actor={ ..f.actor, issuer: profile.issuer, },
      audience=profile.audience,
      start=10L,
      expiry=20L,
      roles=["manager"],
    )
    assert_true(
      policy.decide(Verified(foreign), request, now=10L).reason ==
      ProfileMismatch,
    )
  }
}

///|
test "only configured facts unlock assignments, never scopes or text prefixes" {
  let f = reports()
  let access = f.access()
  let request = @auth.Request::new(f.read, f.atlas)
  assert_false(f.policy([]).decide(access, request, now=10L).allowed())
  for
    requires in [
      @auth.Requirement::HasRole(@auth.Role::parse("manager")),
      InGroup(@auth.Group::parse("team")),
      Holds(@auth.Entitlement::parse("mapped")),
    ] {
    let g = f.grant(f.atlas, f.read, requires~)
    assert_true(f.policy([g]).decide(access, request, now=10L).allowed())
  }
  for
    requires in [
      @auth.Requirement::HasRole(@auth.Role::parse("team")),
      InGroup(@auth.Group::parse("manager")),
      Holds(f.read),
    ] {
    assert_false(
      f
      .policy([f.grant(f.atlas, f.read, requires~)])
      .decide(access, request, now=10L)
      .allowed(),
    )
  }
  let prefix = @auth.Entitlement::parse("reports")
  let policy = @auth.Authority::Current(
    @auth.Policy::new(
      f.profile,
      f.revision,
      entitlements=[prefix, f.read],
      resources=[(f.atlas, None)],
      grants=[f.grant(f.atlas, prefix)],
    ),
  )
  assert_false(policy.decide(access, request, now=10L).allowed())
}

///|
test "provider, policy and target refusals preserve safe evidence" {
  let f = reports()
  let policy = f.policy([])
  let request = @auth.Request::new(f.read, f.atlas)
  let access = f.access()
  let decisions = [
    (policy.decide(Missing, request, now=10L), @auth.Reason::MissingCredential),
    (policy.decide(Rejected, request, now=10L), RejectedCredential),
    (policy.decide(Unavailable, request, now=10L), ProviderUnavailable),
    (
      @auth.Authority::Unavailable.decide(access, request, now=10L),
      AuthorityUnavailable,
    ),
    (@auth.Authority::MissingPolicy.decide(access, request, now=10L), NoPolicy),
    (
      policy.decide(
        access,
        @auth.Request::new(f.read, {
          ..f.atlas,
          id: @auth.ResourceId::parse("unknown"),
        }),
        now=10L,
      ),
      UnknownTarget,
    ),
    (
      policy.decide(
        access,
        @auth.Request::new(@auth.Entitlement::parse("unknown"), f.atlas),
        now=10L,
      ),
      UnknownOperation,
    ),
  ]
  for (d, reason) in decisions {
    assert_true(d.reason == reason && d.grant is None && d.grantor is None)
    assert_false(d.allowed())
    assert_eq(
      d.outcome() == Indeterminate,
      reason == AuthorityUnavailable || reason == ProviderUnavailable,
    )
    assert_true(
      try {
        d.require()
        false
      } catch {
        @auth.Forbidden(r) => r == reason
      },
    )
  }
}

///|
test "malformed snapshots never yield a usable policy" {
  let f = reports()
  let g = f.grant(f.atlas, f.read)
  let other = @auth.Entitlement::parse("other")
  fn rejects(
    resources : ArrayView[(@auth.Resource, @auth.Resource?)],
    edges : ArrayView[(@auth.Entitlement, @auth.Entitlement)],
    grants : ArrayView[@auth.Grant],
    matches : (@auth.PolicyError) -> Bool,
  ) -> Bool {
    try {
      ignore(
        @auth.Policy::new(
          f.profile,
          f.revision,
          entitlements=[f.read, f.manage],
          resources~,
          implications=edges,
          grants~,
        ),
      )
      false
    } catch {
      err => matches(err)
    }
  }
  assert_true(
    rejects([], [(f.read, other)], [], err => err is @auth.UnknownEntitlement),
  )
  assert_true(
    rejects([], [(other, f.read)], [], err => err is @auth.UnknownEntitlement),
  )
  assert_true(
    rejects([], [(f.read, f.read)], [], err => err is @auth.EntitlementCycle),
  )
  assert_true(
    rejects([], [(f.manage, f.read), (f.read, f.manage)], [], err => {
      err is @auth.EntitlementCycle
    }),
  )
  assert_true(
    rejects([(f.atlas, None), (f.atlas, None)], [], [], err => {
      err is @auth.DuplicateResource
    }),
  )
  assert_true(
    rejects([(f.atlas, Some(f.north)), (f.atlas, Some(f.sibling))], [], [], err => {
      err is @auth.DuplicateResource
    }),
  )
  assert_true(
    rejects([(f.atlas, Some(f.north))], [], [], err => {
      err is @auth.UnknownResource
    }),
  )
  assert_true(
    rejects([(f.atlas, Some(f.south)), (f.south, None)], [], [], err => {
      err is @auth.CrossTenant
    }),
  )
  assert_true(
    rejects([(f.atlas, Some(f.atlas))], [], [], err => {
      err is @auth.ResourceCycle
    }),
  )
  assert_true(
    rejects([(f.atlas, Some(f.north)), (f.north, Some(f.atlas))], [], [], err => {
      err is @auth.ResourceCycle
    }),
  )
  assert_true(rejects([], [], [g], err => err is @auth.UnknownResource))
  assert_true(
    rejects([(f.atlas, None)], [], [g, g], err => err is @auth.DuplicateGrant),
  )
  assert_true(
    rejects([(f.atlas, None)], [], [{ ..g, entitlement: other, }], err => {
      err is @auth.UnknownEntitlement
    }),
  )
  assert_true(
    rejects(
      [(f.atlas, None)],
      [],
      [{ ..g, actor: { ..f.actor, issuer: @auth.Issuer::parse("other"), }, }],
      err => err is @auth.WrongIssuer,
    ),
  )
}
