///|
/// One application operation on a resolved resource, with all required scopes.
pub struct Request {
  entitlement : Entitlement
  resource : Resource
  priv scopes : Set[Scope]
}

///|
/// Resolve the target and choose the required scopes in trusted application code.
pub fn Request::new(
  entitlement : Entitlement,
  resource : Resource,
  scopes~ : ArrayView[Scope] = [],
) -> Request {
  let required : Set[Scope] = Set([])
  for scope in scopes {
    required.insert(scope)
  }
  { entitlement, resource, scopes: required, }
}

///|
/// Fetch a current snapshot before each protected effect.
pub(all) enum Authority {
  Current(Policy)
  MissingPolicy
  Unavailable
}

///|
#derive(Eq, Debug)
pub(all) enum Outcome {
  Allow
  Deny
  Indeterminate
}

///|
/// Stable reasons. Neither raw credentials nor claim values are carried here.
#derive(Eq, Debug)
pub(all) enum Reason {
  GrantMatched
  MissingCredential
  RejectedCredential
  ProviderUnavailable
  NoPolicy
  AuthorityUnavailable
  ProfileMismatch
  NotYetValid
  Expired
  UnknownOperation
  UnknownTarget
  InsufficientScope
  NoCoveringGrant
}

///|
/// Only safe references are retained. Serialize only those appropriate for
/// the audit sink. Do not expose detailed refusal reasons to untrusted peers.
pub struct Decision {
  reason : Reason
  entitlement : Entitlement
  resource : Resource
  actor : Principal?
  grantor : Principal?
  grant : GrantId?
  revision : Revision?
}

///|
/// Absence of configured policy is a refusal. A failed lookup is indeterminate.
pub fn Decision::outcome(self : Decision) -> Outcome {
  match self.reason {
    GrantMatched => Allow
    ProviderUnavailable | AuthorityUnavailable => Indeterminate
    _ => Deny
  }
}

///|
/// Only a positive match may start protected work.
pub fn Decision::allowed(self : Decision) -> Bool {
  self.outcome() == Allow
}

///|
/// A typed refusal suitable for a before hook.
#derive(Debug)
pub suberror Forbidden {
  Forbidden(Reason)
}

///|
/// Stop the caller before its first protected effect.
pub fn Decision::require(self : Decision) -> Unit raise Forbidden {
  if !self.allowed() {
    raise Forbidden(self.reason)
  }
}

///|
/// Decide with the current time in Unix seconds. An implication and an
/// inherited resource must both be covered by the same assignment.
pub fn Authority::decide(
  self : Authority,
  caller : Verification[Access],
  request : Request,
  now~ : Int64,
) -> Decision {
  let revision = match self {
    Current(policy) => Some(policy.revision)
    _ => None
  }
  let actor = match caller {
    Verified(access) => Some(access.actor)
    _ => None
  }
  fn result(reason : Reason, via : Grant?) -> Decision {
    {
      reason,
      entitlement: request.entitlement,
      resource: request.resource,
      actor,
      grantor: match via {
        Some(g) => g.grantor
        None => None
      },
      grant: via.map(g => g.id),
      revision,
    }
  }
  let access = match caller {
    Missing => return result(MissingCredential, None)
    Rejected => return result(RejectedCredential, None)
    Unavailable => return result(ProviderUnavailable, None)
    Verified(value) => value
  }
  let policy = match self {
    MissingPolicy => return result(NoPolicy, None)
    Unavailable => return result(AuthorityUnavailable, None)
    Current(value) => value
  }
  if policy.profile.issuer != access.actor.issuer ||
    policy.profile.audience != access.audience {
    return result(ProfileMismatch, None)
  }
  if now < access.start {
    return result(NotYetValid, None)
  }
  if now >= access.expiry {
    return result(Expired, None)
  }
  if !policy.stronger.contains(request.entitlement) {
    return result(UnknownOperation, None)
  }
  if !policy.parents.contains(request.resource) {
    return result(UnknownTarget, None)
  }
  for scope in request.scopes {
    if !access.scopes.contains(scope) {
      return result(InsufficientScope, None)
    }
  }
  guard policy.grants.get(access.actor) is Some(entries) else {
    return result(NoCoveringGrant, None)
  }
  let covering = policy.covering(request.entitlement)
  let ancestors : Set[Resource] = Set([])
  let mut cursor = policy.parents[request.resource]
  while cursor is Some(parent) {
    ancestors.insert(parent)
    cursor = policy.parents[parent]
  }
  for grant in entries {
    if !covering.contains(grant.entitlement) {
      continue
    }
    if grant.resource != request.resource &&
      !(grant.extent == Subtree && ancestors.contains(grant.resource)) {
      continue
    }
    if grant.requires is Some(fact) && !policy.satisfies(access, fact) {
      continue
    }
    return result(GrantMatched, Some(grant))
  }
  result(NoCoveringGrant, None)
}
