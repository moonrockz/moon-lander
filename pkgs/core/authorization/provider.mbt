///|
/// The host selects a trusted issuer and API before it reads a credential.
#derive(Eq)
pub(all) struct Profile {
  issuer : Issuer
  audience : Audience
}

///|
/// A sign-in result. It cannot be passed as access evidence.
pub(all) struct Identity {
  principal : Principal
}

///|
/// The boundary reports no credential, invalid evidence and infrastructure
/// failure separately. Only Verified contains a value.
pub(all) enum Verification[T] {
  Missing
  Rejected
  Unavailable
  Verified(T)
}

///|
/// A host owns the callback, transport, secure randomness, clock and session.
/// Bind the callback to the provider instance for this transaction.
pub(open) trait SignInProvider {
  fn complete(Self) -> Verification[Identity]
}

///|
/// Verify a credential for this API, including token purpose and signature
/// or active introspection. The host owns the credential type and all I/O.
/// Time is Unix seconds. A host can finish asynchronous work before this call.
pub(open) trait AccessProvider {
  fn verify(Self, Profile, Int64) -> Verification[Access]
}

///|
/// A claim name in a refusal, without the value that failed to parse.
#derive(Debug, Eq)
pub(all) enum Claim {
  Roles
  Groups
  Entitlements
  Scopes
}

///|
/// Fail the entire mapping if a configured claim is malformed.
#derive(Debug)
pub suberror MappingError {
  WrongProfile
  InvalidInterval
  InvalidClaim(Claim)
}

///|
/// A grant can require one explicit fact in the verified profile.
#derive(Eq, Hash)
pub(all) enum Requirement {
  HasRole(Role)
  InGroup(Group)
  Holds(Entitlement)
}

///|
/// Immutable, verified API or workload evidence. Only a trusted host can
/// vouch for the raw inputs. The validity interval is [start, expiry).
pub struct Access {
  priv actor : Principal
  priv audience : Audience
  priv start : Int64
  priv expiry : Int64
  priv facts : Set[Requirement]
  priv scopes : Set[Scope]
}

///|
/// The actor to which this evidence is bound.
pub fn Access::actor(self : Access) -> Principal {
  self.actor
}

///|
/// The first Unix second at which this evidence is no longer current.
pub fn Access::expiry(self : Access) -> Int64 {
  self.expiry
}

///|
/// Map only verified facts. The host selects the configured claim paths for
/// this issuer and audience. A missing optional claim contributes no facts.
/// Each list uses strings. OAuth scope is a space-separated string.
/// This constructor does not authenticate a token or select its issuer.
pub fn Profile::from_verified(
  self : Profile,
  actor~ : Principal,
  audience~ : Audience,
  start~ : Int64,
  expiry~ : Int64,
  roles? : Json,
  groups? : Json,
  entitlements? : Json,
  scope? : Json,
) -> Access raise MappingError {
  guard self.issuer == actor.issuer && self.audience == audience else {
    raise WrongProfile
  }
  guard start < expiry else { raise InvalidInterval }
  let facts : Set[Requirement] = Set([])
  fn collect(
    input : Json?,
    field : Claim,
    parse : (String) -> Requirement raise NameError,
  ) -> Unit raise MappingError {
    guard input is Some(value) else { return }
    guard value is Array(values) else { raise InvalidClaim(field) }
    for item in values {
      guard item is String(name) else { raise InvalidClaim(field) }
      facts.insert(parse(name) catch { _ => raise InvalidClaim(field) })
    }
  }
  collect(roles, Roles, s => HasRole(Role::parse(s)))
  collect(groups, Groups, s => InGroup(Group::parse(s)))
  collect(entitlements, Entitlements, s => Holds(Entitlement::parse(s)))
  let scopes : Set[Scope] = Set([])
  if scope is Some(value) {
    guard value is String(words) else { raise InvalidClaim(Scopes) }
    for word in words.split(" ") {
      scopes.insert(
        Scope::parse(word.to_owned()) catch {
          _ => raise InvalidClaim(Scopes)
        },
      )
    }
  }
  { actor, audience, start, expiry, facts, scopes, }
}
