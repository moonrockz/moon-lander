///|
/// An invalid name. Never include the untrusted value in diagnostics.
#derive(Debug)
pub suberror NameError {
  EmptyName(String)
  InvalidScope
  InvalidKind
}

///|
fn nonempty(text : String, field : String) -> String raise NameError {
  if text.is_empty() {
    raise EmptyName(field)
  }
  text
}

///|
/// The authority that issued the identity. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Issuer {
  priv text : String
}

///|
pub extend Issuer with Eq::{equal, not_equal}

///|
pub extend Issuer with Hash::{hash, hash_combine}

///|
/// Parse a nonempty authority that issued the identity.
pub fn Issuer::parse(text : String) -> Issuer raise NameError {
  { text: nonempty(text, "Issuer"), }
}

///|
/// Get the original spelling.
pub fn Issuer::text(self : Issuer) -> String {
  self.text
}

///|
/// The subject local to an issuer. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Subject {
  priv text : String
}

///|
pub extend Subject with Eq::{equal, not_equal}

///|
pub extend Subject with Hash::{hash, hash_combine}

///|
/// Parse a nonempty subject local to an issuer.
pub fn Subject::parse(text : String) -> Subject raise NameError {
  { text: nonempty(text, "Subject"), }
}

///|
/// Get the original spelling.
pub fn Subject::text(self : Subject) -> String {
  self.text
}

///|
/// The API that accepts the evidence. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Audience {
  priv text : String
}

///|
pub extend Audience with Eq::{equal, not_equal}

///|
pub extend Audience with Hash::{hash, hash_combine}

///|
/// Parse a nonempty API that accepts the evidence.
pub fn Audience::parse(text : String) -> Audience raise NameError {
  { text: nonempty(text, "Audience"), }
}

///|
/// Get the original spelling.
pub fn Audience::text(self : Audience) -> String {
  self.text
}

///|
/// The delegated OAuth scope. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Scope {
  priv text : String
}

///|
pub extend Scope with Eq::{equal, not_equal}

///|
pub extend Scope with Hash::{hash, hash_combine}

///|
/// Parse a nonempty delegated OAuth scope. Use the scope-token syntax of RFC 6749.
pub fn Scope::parse(text : String) -> Scope raise NameError {
  for ch in text {
    if ch < '!' || ch > '~' || ch == '"' || ch == '\\' {
      raise InvalidScope
    }
  }
  { text: nonempty(text, "Scope"), }
}

///|
/// Get the original spelling.
pub fn Scope::text(self : Scope) -> String {
  self.text
}

///|
/// The application role. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Role {
  priv text : String
}

///|
pub extend Role with Eq::{equal, not_equal}

///|
pub extend Role with Hash::{hash, hash_combine}

///|
/// Parse a nonempty application role.
pub fn Role::parse(text : String) -> Role raise NameError {
  { text: nonempty(text, "Role"), }
}

///|
/// Get the original spelling.
pub fn Role::text(self : Role) -> String {
  self.text
}

///|
/// The group from an issuer. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Group {
  priv text : String
}

///|
pub extend Group with Eq::{equal, not_equal}

///|
pub extend Group with Hash::{hash, hash_combine}

///|
/// Parse a nonempty group from an issuer.
pub fn Group::parse(text : String) -> Group raise NameError {
  { text: nonempty(text, "Group"), }
}

///|
/// Get the original spelling.
pub fn Group::text(self : Group) -> String {
  self.text
}

///|
/// The application permission. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Entitlement {
  priv text : String
}

///|
pub extend Entitlement with Eq::{equal, not_equal}

///|
pub extend Entitlement with Hash::{hash, hash_combine}

///|
/// Parse a nonempty application permission.
pub fn Entitlement::parse(text : String) -> Entitlement raise NameError {
  { text: nonempty(text, "Entitlement"), }
}

///|
/// Get the original spelling.
pub fn Entitlement::text(self : Entitlement) -> String {
  self.text
}

///|
/// The resource isolation boundary. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Tenant {
  priv text : String
}

///|
pub extend Tenant with Eq::{equal, not_equal}

///|
pub extend Tenant with Hash::{hash, hash_combine}

///|
/// Parse a nonempty resource isolation boundary.
pub fn Tenant::parse(text : String) -> Tenant raise NameError {
  { text: nonempty(text, "Tenant"), }
}

///|
/// Get the original spelling.
pub fn Tenant::text(self : Tenant) -> String {
  self.text
}

///|
/// The kind of resource. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct ResourceKind {
  priv text : String
}

///|
pub extend ResourceKind with Eq::{equal, not_equal}

///|
pub extend ResourceKind with Hash::{hash, hash_combine}

///|
/// Parse a nonempty kind of resource.
pub fn ResourceKind::parse(text : String) -> ResourceKind raise NameError {
  { text: nonempty(text, "ResourceKind"), }
}

///|
/// Get the original spelling.
pub fn ResourceKind::text(self : ResourceKind) -> String {
  self.text
}

///|
/// The local resource identifier. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct ResourceId {
  priv text : String
}

///|
pub extend ResourceId with Eq::{equal, not_equal}

///|
pub extend ResourceId with Hash::{hash, hash_combine}

///|
/// Parse a nonempty local resource identifier.
pub fn ResourceId::parse(text : String) -> ResourceId raise NameError {
  { text: nonempty(text, "ResourceId"), }
}

///|
/// Get the original spelling.
pub fn ResourceId::text(self : ResourceId) -> String {
  self.text
}

///|
/// The opaque assignment reference. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct GrantId {
  priv text : String
}

///|
pub extend GrantId with Eq::{equal, not_equal}

///|
pub extend GrantId with Hash::{hash, hash_combine}

///|
/// Parse a nonempty opaque assignment reference.
pub fn GrantId::parse(text : String) -> GrantId raise NameError {
  { text: nonempty(text, "GrantId"), }
}

///|
/// Get the original spelling.
pub fn GrantId::text(self : GrantId) -> String {
  self.text
}

///|
/// The opaque policy revision. Comparison is exact and case-sensitive.
#derive(Eq, Hash)
pub struct Revision {
  priv text : String
}

///|
pub extend Revision with Eq::{equal, not_equal}

///|
pub extend Revision with Hash::{hash, hash_combine}

///|
/// Parse a nonempty opaque policy revision.
pub fn Revision::parse(text : String) -> Revision raise NameError {
  { text: nonempty(text, "Revision"), }
}

///|
/// Get the original spelling.
pub fn Revision::text(self : Revision) -> String {
  self.text
}

///|
/// The principal type is part of the identity, also for client credentials.
#derive(Eq, Hash, Debug)
pub(all) enum Kind {
  Person
  Service
  Agent
}

///|
/// Parse a configured caller kind. Unknown values never default to a person.
pub fn Kind::parse(text : String) -> Kind raise NameError {
  match text {
    "person" => Person
    "service" => Service
    "agent" => Agent
    _ => raise InvalidKind
  }
}

///|
/// A stable identity. The host chooses the kind from the verified profile.
#derive(Eq, Hash)
pub(all) struct Principal {
  issuer : Issuer
  subject : Subject
  kind : Kind
}

///|
/// Local identifiers can repeat in another tenant or resource kind.
#derive(Eq, Hash)
pub(all) struct Resource {
  tenant : Tenant
  kind : ResourceKind
  id : ResourceId
}
