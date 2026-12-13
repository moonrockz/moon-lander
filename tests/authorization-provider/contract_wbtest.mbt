///|
/// The transaction owns the callback and keeps tokens out of Identity.
priv struct Transaction {
  host : Host
  mut tokens : Tokens?
}

///|
fn principal(subject : String) -> @auth.Principal raise @auth.NameError {
  {
    issuer: @auth.Issuer::parse("https://issuer.invalid"),
    subject: @auth.Subject::parse(subject),
    kind: Person,
  }
}

///|
impl @auth.SignInProvider for Transaction with fn complete(self) {
  self.tokens = None
  let (subject, tokens) = login(self.host) catch {
    Unavailable => return Unavailable
    Refused => return Rejected
  }
  let who = principal(subject) catch { _ => return Rejected }
  self.tokens = Some(tokens)
  Verified({ principal: who, })
}

///|
priv enum Evidence {
  Bearer(Host, String)
  Introspection(Bool?)
}

///|
impl @auth.AccessProvider for Evidence with fn verify(self, profile, now) {
  let claims : Map[String, Json] = match self {
    Bearer(host, token) => {
      let verifier = { ..host, clock: () => now, }
      verify_token(verifier, token, "at+jwt", "reports") catch {
        Refused => return Rejected
        Unavailable => return Unavailable
      }
    }
    Introspection(None) => return Unavailable
    Introspection(Some(false)) => return Rejected
    Introspection(Some(true)) =>
      {
        "sub": "ana",
        "aud": "reports",
        "iat": 1699999900,
        "exp": 1700000300,
        "scope": "reports",
        "roles": ["reader"],
      }
  }
  guard claims.get("sub") is Some(String(name)) &&
    claims.get("aud") is Some(String(api)) &&
    claims.get("iat") is Some(Number(iat, ..)) &&
    claims.get("exp") is Some(Number(exp, ..)) else {
    return Rejected
  }
  let start = iat.to_int64()
  let expiry = exp.to_int64()
  guard now >= start && now < expiry else { return Rejected }
  let actor = principal(name) catch { _ => return Rejected }
  let audience = @auth.Audience::parse(api) catch { _ => return Rejected }
  let access = profile.from_verified(
    actor~,
    audience~,
    start~,
    expiry~,
    scope?=claims.get("scope"),
    roles?=claims.get("roles"),
  ) catch {
    _ => return Rejected
  }
  Verified(access)
}

///|
test "IDP-2 signed and introspected access require an Atlas grant" {
  let tx : Transaction = {
    host: issuer_host(Healthy, fixture_seed()),
    tokens: None,
  }
  let actor = principal("ana")
  let sign_in : &@auth.SignInProvider = tx
  guard sign_in.complete() is Verified(identity) &&
    identity.principal == actor &&
    tx.tokens is Some(tokens) else {
    fail("sign-in failed")
  }
  let profile : @auth.Profile = {
    issuer: actor.issuer,
    audience: @auth.Audience::parse("reports"),
  }
  let atlas : @auth.Resource = {
    tenant: @auth.Tenant::parse("North"),
    kind: @auth.ResourceKind::parse("project"),
    id: @auth.ResourceId::parse("Atlas"),
  }
  let read = @auth.Entitlement::parse("reports.read")
  let request = @auth.Request::new(read, atlas, scopes=[
    @auth.Scope::parse("reports"),
  ])
  let grant = @auth.Grant::new(
    @auth.GrantId::parse("1"),
    actor~,
    resource=atlas,
    entitlement=read,
    requires=HasRole(@auth.Role::parse("reader")),
  )
  let mut reads = 0
  for grants in [[grant], []] {
    let authority = @auth.Authority::Current(
      @auth.Policy::new(
        profile,
        @auth.Revision::parse("v1"),
        entitlements=[read],
        resources=[(atlas, None)],
        grants=grants[:],
      ),
    )
    fn check(provider : &@auth.AccessProvider) -> @auth.Reason {
      let now = 1700000000L
      let decision = authority.decide(
        provider.verify(profile, now),
        request,
        now~,
      )
      if decision.allowed() {
        reads += 1
      }
      decision.reason
    }
    let expected = if grants.is_empty() {
      @auth.Reason::NoCoveringGrant
    } else {
      @auth.Reason::GrantMatched
    }
    assert_true(check(Evidence::Bearer(tx.host, tokens.access)) == expected)
    assert_true(check(Evidence::Introspection(Some(true))) == expected)
    assert_true(
      check(Evidence::Introspection(Some(false))) == RejectedCredential,
    )
    assert_true(check(Evidence::Introspection(None)) == ProviderUnavailable)
    assert_true(
      check(Evidence::Bearer(tx.host, tokens.identity)) == RejectedCredential,
    )
    for fault in [WrongApi, Issuer, Signature, Expiry, KeysUnavailable] {
      let host = issuer_host(fault, fixture_seed())
      let (bad, _) = exchange(host)
      let reason = check(Evidence::Bearer(host, bad.access))
      if fault == KeysUnavailable {
        assert_true(reason == ProviderUnavailable)
      } else {
        assert_true(reason == RejectedCredential)
      }
    }
  }
  assert_eq(reads, 2)
}

///|
test "the public contract retains no session on refused or unavailable sign-in" {
  for
    fault in [
      State,
      Nonce,
      Issuer,
      Audience,
      Signature,
      Expiry,
      Offline,
      NoClock,
      NoEntropy,
      KeysUnavailable,
    ] {
    let tx : Transaction = {
      host: issuer_host(fault, fixture_seed()),
      tokens: None,
    }
    let sign_in : &@auth.SignInProvider = tx
    match fault {
      Offline | NoClock | NoEntropy | KeysUnavailable =>
        assert_true(sign_in.complete() is Unavailable)
      _ => assert_true(sign_in.complete() is Rejected)
    }
    assert_true(tx.tokens is None)
  }
}

///|
test "a code requires the original verifier and works only once" {
  let host = issuer_host(Healthy, fixture_seed())
  for verifier in ["wrong", "original"] {
    guard (host.http)(Authorize("state", "nonce", encode(digest("original"))))
      is Callback(_, code) else {
      fail("missing callback")
    }
    fn redeem(value : String) -> Bool {
      try ((host.http)(Exchange(code, value)) is Issued(_)) catch {
        _ => false
      }
    }
    assert_eq(redeem(verifier), verifier == "original")
    assert_false(redeem("original"))
  }
}
