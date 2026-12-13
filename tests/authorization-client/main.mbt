///|
// The host holds this transaction across the two HTTP round trips. None of
// these inputs come from the callback or from claims in an unverified token.
#derive(FromJson)
priv struct Transaction {
  issuer : String
  state : String
  nonce : String
  verifier : String
}

///|
fn Transaction::authorize(self : Transaction) -> String {
  let challenge = @oauth.PkceCodeChallenge::from_verifier_s256(
    @oauth.PkceCodeVerifier::new(self.verifier),
  )
  @oauth.AuthorizationRequest::new_with_pkce(
    @oauth.AuthUrl::new(self.issuer + "/authorize"),
    @oauth.ClientId::new("client"),
    @oauth.RedirectUrl::new(self.issuer + "/callback"),
    [@oauth.Scope::openid(), @oauth.Scope::new("reports")],
    @oauth.CsrfToken::new(self.state),
    challenge,
  )
  .with_nonce(@oauth.Nonce::new(self.nonce))
  .build_authorization_url()
}

///|
// This issuer returns exactly two unreserved base64url fields. Reject
// duplicate parameters, partial matches and callbacks for another origin.
fn Transaction::redeem(self : Transaction, callback : String) -> String? {
  guard callback.strip_prefix(self.issuer + "/callback?") is Some(query) else {
    return None
  }
  let fields : Map[String, String] = Map([])
  for field in query.split("&") {
    guard field.split("=").to_array() is [key, value] &&
      !value.is_empty() &&
      !fields.contains(key.to_owned()) else {
      return None
    }
    fields[key.to_owned()] = value.to_owned()
  }
  guard fields.length() == 2 &&
    fields.get("state") == Some(self.state) &&
    fields.get("code") is Some(code) else {
    return None
  }
  Some(
    @oauth.TokenRequest::new_with_pkce(
      @oauth.TokenUrl::new(self.issuer + "/token"),
      @oauth.ClientId::new("client"),
      @oauth.ClientSecret::new("public-test-fixture"),
      code,
      @oauth.RedirectUrl::new(self.issuer + "/callback"),
      @oauth.PkceCodeVerifier::new(self.verifier),
    ).build_request_body(),
  )
}

///|
priv struct Provider {
  issuer : @auth.Issuer
  nonce : String
  now : Int64
  key : @ed25519.PublicKey
  identity : String
  access : String
}

///|
fn Provider::verify_claims(
  self : Provider,
  token : String,
  typ : String,
  audience : String,
) -> Map[String, Json] raise {
  guard @jwt.header(token[:]).get("kid") == Some(Json::string("issuer")) else {
    fail("unexpected key")
  }
  @jwt.verify(
    token[:],
    EdDSA,
    self.key,
    now=At(self.now),
    policy=@jwt.Policy::new(
      typ~,
      issuer=self.issuer.text(),
      audience=[audience],
      required=["iat", "exp", "sub"],
      leeway=0,
    ),
  )
}

///|
impl @auth.SignInProvider for Provider with fn complete(self) {
  let claims = self.verify_claims(self.identity, "JWT", "client") catch {
    _ => return Rejected
  }
  guard claims.get("nonce") == Some(Json::string(self.nonce)) &&
    claims.get("sub") is Some(String(subject)) else {
    return Rejected
  }
  let subject = @auth.Subject::parse(subject) catch { _ => return Rejected }
  Verified({ principal: { issuer: self.issuer, subject, kind: Person, }, })
}

///|
impl @auth.AccessProvider for Provider with fn verify(self, profile, now) {
  guard now == self.now else { return Unavailable }
  let claims = self.verify_claims(
    self.access,
    "at+jwt",
    profile.audience.text(),
  ) catch {
    _ => return Rejected
  }
  guard claims.get("sub") is Some(String(subject)) &&
    claims.get("iat") is Some(Number(start, ..)) &&
    claims.get("exp") is Some(Number(expiry, ..)) else {
    return Rejected
  }
  let subject = @auth.Subject::parse(subject) catch { _ => return Rejected }
  let access = profile.from_verified(
    actor={ issuer: self.issuer, subject, kind: Person, },
    audience=profile.audience,
    start=start.to_int64(),
    expiry=expiry.to_int64(),
    scope?=claims.get("scope"),
    roles?=claims.get("roles"),
  ) catch {
    _ => return Rejected
  }
  Verified(access)
}

///|
fn exercise(provider : Provider) -> String raise {
  let actor : @auth.Principal = {
    issuer: provider.issuer,
    subject: @auth.Subject::parse("ana"),
    kind: Person,
  }
  let sign_in : &@auth.SignInProvider = provider
  guard sign_in.complete() is Verified(identity) && identity.principal == actor else {
    return "identity-rejected"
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
  let api : &@auth.AccessProvider = provider
  let evidence = api.verify(profile, provider.now)
  let mut effects = 0
  for grants in [[], [grant]] {
    let authority = @auth.Authority::Current(
      @auth.Policy::new(
        profile,
        @auth.Revision::parse("v1"),
        entitlements=[read],
        resources=[(atlas, None)],
        grants=grants[:],
      ),
    )
    let decision = authority.decide(evidence, request, now=provider.now)
    if decision.allowed() {
      effects += 1
    }
    match evidence {
      Rejected =>
        assert_true(decision.reason == RejectedCredential && effects == 0)
      Verified(access) => {
        assert_true(access.actor() == identity.principal)
        if grants.is_empty() {
          assert_true(decision.reason == NoCoveringGrant && effects == 0)
        } else {
          assert_true(decision.reason == GrantMatched && effects == 1)
        }
      }
      _ => fail("missing access result")
    }
  }
  if effects == 1 {
    "atlas-read"
  } else {
    "api-rejected"
  }
}

///|
fn step(input : Json) -> String raise {
  guard input is { "transaction": transaction, "phase": String(phase), .. } else {
    fail("missing host transaction")
  }
  let tx : Transaction = @json.from_json(transaction)
  guard tx.state.length() == 43 &&
    tx.nonce.length() == 43 &&
    tx.verifier.length() == 43 else {
    return "unavailable"
  }
  match (phase, input) {
    ("begin", _) => tx.authorize()
    ("callback", { "url": String(url), .. }) =>
      tx.redeem(url).unwrap_or("callback-rejected")
    (
      "complete",
      {
        "response": String(body),
        "jwks": String(keys),
        "now": Number(now, ..),
        ..
      },
    ) => {
      guard @oauth.parse_token_response(body) is Ok(tokens) &&
        tokens.token_type == "Bearer" &&
        tokens.id_token is Some(identity) else {
        return "identity-rejected"
      }
      guard @jwk.Set::parse(keys[:], skip=false).pick(alg="EdDSA", id="issuer")
        is Some(jwk) &&
        jwk.material() is Okp(curve="Ed25519", x~, secret=None) else {
        return "unavailable"
      }
      exercise({
        issuer: @auth.Issuer::parse(tx.issuer),
        nonce: tx.nonce,
        key: @ed25519.PublicKey::new(x[:]),
        now: now.to_int64(),
        identity,
        access: tokens.access_token.to_string(),
      })
    }
    _ => "unavailable"
  }
}

///|
// Only synthetic test data crosses this private process boundary. The host
// captures stdout and never prints the authorization URL or token request.
fn main {
  let result = try {
    let input = @env.get_env_var("LANDER_TEST_OIDC").unwrap_or("")
    step(@json.parse(input))
  } catch {
    _ => @env.exit(1)
  }
  println(result)
}
