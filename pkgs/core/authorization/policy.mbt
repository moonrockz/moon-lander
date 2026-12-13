///|
/// The default grant covers just the named resource.
#derive(Eq, Debug)
pub(all) enum Extent {
  Exact
  Subtree
}

///|
/// A trusted assignment for a specific actor. A grantor records delegation,
/// never the source of additional permissions.
pub(all) struct Grant {
  id : GrantId
  actor : Principal
  grantor : Principal?
  resource : Resource
  entitlement : Entitlement
  extent : Extent
  requires : Requirement?
}

///|
/// Without a condition this is a direct assignment. Use a verified fact for
/// a conditional assignment. Scopes are checked separately on the request.
pub fn Grant::new(
  id : GrantId,
  actor~ : Principal,
  resource~ : Resource,
  entitlement~ : Entitlement,
  extent~ : Extent = Exact,
  grantor? : Principal,
  requires? : Requirement,
) -> Grant {
  { id, actor, grantor, resource, entitlement, extent, requires, }
}

///|
/// Invalid snapshots are rejected as a whole.
#derive(Debug, Eq)
pub suberror PolicyError {
  UnknownEntitlement
  EntitlementCycle
  DuplicateResource
  UnknownResource
  CrossTenant
  ResourceCycle
  DuplicateGrant
  WrongIssuer
}

///|
/// A validated snapshot. Edges point from the requested permission back
/// toward stronger permissions, and from children to their parents.
pub struct Policy {
  priv profile : Profile
  priv revision : Revision
  priv stronger : Map[Entitlement, Array[Entitlement]]
  priv parents : Map[Resource, Resource?]
  priv grants : Map[Principal, Array[Grant]]
  priv groups_by_role : Map[Role, Set[Group]]
}

///|
/// Remove nodes in topological order without recursion on untrusted depth.
fn[T : Hash + Eq] acyclic(edges : Map[T, Array[T]]) -> Bool {
  let counts : Map[T, Int32] = Map([])
  for node, _ in edges {
    counts[node] = 0
  }
  for _, targets in edges {
    for target in targets {
      counts[target] = counts[target] + 1
    }
  }
  let ready : Array[T] = []
  for node, n in counts {
    if n == 0 {
      ready.push(node)
    }
  }
  let mut i = 0
  while i < ready.length() {
    for next in edges[ready[i]] {
      counts[next] = counts[next] - 1
      if counts[next] == 0 {
        ready.push(next)
      }
    }
    i += 1
  }
  i == counts.length()
}

///|
/// Build a snapshot from trusted configuration. An implication (a, b) means
/// that a implies b. Resource pairs are (child, optional parent). A second
/// definition of the same resource is invalid even if its parent is unchanged.
/// Each (group, role) mapping enables that role only for this profile.
pub fn Policy::new(
  profile : Profile,
  revision : Revision,
  entitlements~ : ArrayView[Entitlement],
  resources~ : ArrayView[(Resource, Resource?)],
  implications~ : ArrayView[(Entitlement, Entitlement)] = [],
  grants~ : ArrayView[Grant] = [],
  group_roles~ : ArrayView[(Group, Role)] = [],
) -> Policy raise PolicyError {
  let stronger : Map[Entitlement, Array[Entitlement]] = Map([])
  for e in entitlements {
    stronger[e] = []
  }
  for pair in implications {
    let (a, b) = pair
    guard stronger.contains(a) && stronger.contains(b) else {
      raise UnknownEntitlement
    }
    stronger[b].push(a)
  }
  guard acyclic(stronger) else { raise EntitlementCycle }
  let parents : Map[Resource, Resource?] = Map([])
  for pair in resources {
    let (child, parent) = pair
    guard !parents.contains(child) else { raise DuplicateResource }
    parents[child] = parent
  }
  let links : Map[Resource, Array[Resource]] = Map([])
  for child, parent in parents {
    match parent {
      None => links[child] = []
      Some(p) => {
        guard child.tenant == p.tenant else { raise CrossTenant }
        guard parents.contains(p) else { raise UnknownResource }
        links[child] = [p]
      }
    }
  }
  guard acyclic(links) else { raise ResourceCycle }
  let ids : Set[GrantId] = Set([])
  let by_actor : Map[Principal, Array[Grant]] = Map([])
  for g in grants {
    guard g.actor.issuer == profile.issuer else { raise WrongIssuer }
    guard parents.contains(g.resource) else { raise UnknownResource }
    guard stronger.contains(g.entitlement) else { raise UnknownEntitlement }
    guard !ids.contains(g.id) else { raise DuplicateGrant }
    ids.insert(g.id)
    if !by_actor.contains(g.actor) {
      by_actor[g.actor] = []
    }
    by_actor[g.actor].push(g)
  }
  // When several assignments match, choose stable evidence in ID order.
  for _, entries in by_actor {
    entries.sort_by((a, b) => a.id.text().compare(b.id.text()))
  }
  let groups_by_role : Map[Role, Set[Group]] = Map([])
  for (group, role) in group_roles {
    if !groups_by_role.contains(role) {
      groups_by_role[role] = Set([])
    }
    groups_by_role[role].insert(group)
  }
  { profile, revision, stronger, parents, grants: by_actor, groups_by_role, }
}

///|
fn Policy::satisfies(
  self : Policy,
  access : Access,
  fact : Requirement,
) -> Bool {
  if access.facts.contains(fact) {
    return true
  }
  guard fact is HasRole(role) && self.groups_by_role.get(role) is Some(groups) else {
    return false
  }
  for group in groups {
    if access.facts.contains(InGroup(group)) {
      return true
    }
  }
  false
}

///|
/// Visit each reachable node at most once, including diamonds.
fn Policy::covering(self : Policy, wanted : Entitlement) -> Set[Entitlement] {
  let seen = Set([wanted])
  let queue = [wanted]
  let mut index = 0
  while index < queue.length() {
    for e in self.stronger[queue[index]] {
      if !seen.contains(e) {
        seen.insert(e)
        queue.push(e)
      }
    }
    index += 1
  }
  seen
}
