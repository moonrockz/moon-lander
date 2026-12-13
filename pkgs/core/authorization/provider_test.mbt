///|
test "the adapter must supply a known caller kind" {
  assert_true(@auth.Kind::parse("person") == Person)
  assert_true(@auth.Kind::parse("service") == Service)
  assert_true(@auth.Kind::parse("agent") == Agent)
  for name in ["", "Person", "anonymous"] {
    assert_true(
      try {
        ignore(@auth.Kind::parse(name))
        false
      } catch {
        @auth.InvalidKind => true
        _ => false
      },
    )
  }
}

///|
test "opaque names are nonempty and round-trip exactly" {
  assert_eq(@auth.Issuer::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Issuer::parse(""))
      false
    } catch {
      @auth.EmptyName("Issuer") => true
      _ => false
    },
  )
  assert_eq(@auth.Subject::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Subject::parse(""))
      false
    } catch {
      @auth.EmptyName("Subject") => true
      _ => false
    },
  )
  assert_eq(@auth.Audience::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Audience::parse(""))
      false
    } catch {
      @auth.EmptyName("Audience") => true
      _ => false
    },
  )
  assert_eq(@auth.Scope::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Scope::parse(""))
      false
    } catch {
      @auth.EmptyName("Scope") => true
      _ => false
    },
  )
  assert_eq(@auth.Role::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Role::parse(""))
      false
    } catch {
      @auth.EmptyName("Role") => true
      _ => false
    },
  )
  assert_eq(@auth.Group::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Group::parse(""))
      false
    } catch {
      @auth.EmptyName("Group") => true
      _ => false
    },
  )
  assert_eq(@auth.Entitlement::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Entitlement::parse(""))
      false
    } catch {
      @auth.EmptyName("Entitlement") => true
      _ => false
    },
  )
  assert_eq(@auth.Tenant::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Tenant::parse(""))
      false
    } catch {
      @auth.EmptyName("Tenant") => true
      _ => false
    },
  )
  assert_eq(@auth.ResourceKind::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.ResourceKind::parse(""))
      false
    } catch {
      @auth.EmptyName("ResourceKind") => true
      _ => false
    },
  )
  assert_eq(@auth.ResourceId::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.ResourceId::parse(""))
      false
    } catch {
      @auth.EmptyName("ResourceId") => true
      _ => false
    },
  )
  assert_eq(@auth.GrantId::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.GrantId::parse(""))
      false
    } catch {
      @auth.EmptyName("GrantId") => true
      _ => false
    },
  )
  assert_eq(@auth.Revision::parse("A").text(), "A")
  assert_true(
    try {
      ignore(@auth.Revision::parse(""))
      false
    } catch {
      @auth.EmptyName("Revision") => true
      _ => false
    },
  )
}

///|
test "scope-token has an exact ASCII alphabet" {
  for good in ["!", "#", "[", "]", "~", "a:b"] {
    assert_eq(@auth.Scope::parse(good).text(), good)
  }
  for bad in [" ", "\"", "\\", "\u007f", "é", "read write"] {
    assert_true(
      try {
        ignore(@auth.Scope::parse(bad))
        false
      } catch {
        @auth.InvalidScope => true
        _ => false
      },
    )
  }
}

///|
test "verified lists fail atomically and do not retain raw values in errors" {
  let issuer = @auth.Issuer::parse("issuer")
  let audience = @auth.Audience::parse("api")
  let profile : @auth.Profile = { issuer, audience, }
  let actor : @auth.Principal = {
    issuer,
    subject: @auth.Subject::parse("a"),
    kind: Person,
  }
  for bad in [Json::number(1), ["sensitive", 9], [""], "reader", null] {
    assert_true(
      try {
        ignore(
          profile.from_verified(
            actor~,
            audience~,
            start=0L,
            expiry=1L,
            roles=bad,
          ),
        )
        false
      } catch {
        @auth.InvalidClaim(Roles) => true
        _ => false
      },
    )
  }
  for bad in [Json::string(""), "a  b", " a", "b ", "a\tb", ["a"]] {
    assert_true(
      try {
        ignore(
          profile.from_verified(
            actor~,
            audience~,
            start=0L,
            expiry=1L,
            scope=bad,
          ),
        )
        false
      } catch {
        @auth.InvalidClaim(Scopes) => true
        _ => false
      },
    )
  }
  assert_true(
    try {
      ignore(
        profile.from_verified(actor~, audience~, start=0L, expiry=1L, groups=[
          false,
        ]),
      )
      false
    } catch {
      @auth.InvalidClaim(Groups) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(
        profile.from_verified(
          actor~,
          audience~,
          start=0L,
          expiry=1L,
          entitlements=42,
        ),
      )
      false
    } catch {
      @auth.InvalidClaim(Entitlements) => true
      _ => false
    },
  )
  for expiry in [0L, -1L] {
    assert_true(
      try {
        ignore(profile.from_verified(actor~, audience~, start=0L, expiry~))
        false
      } catch {
        @auth.InvalidInterval => true
        _ => false
      },
    )
  }
  for
    other in [
      { ..profile, issuer: @auth.Issuer::parse("Issuer"), },
      { ..profile, audience: @auth.Audience::parse("API"), },
    ] {
    assert_true(
      try {
        ignore(other.from_verified(actor~, audience~, start=0L, expiry=1L))
        false
      } catch {
        @auth.WrongProfile => true
        _ => false
      },
    )
  }
}
