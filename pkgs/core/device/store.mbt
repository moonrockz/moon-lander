///|
/// The caller supplies separate application and opaque entry identifiers.
pub suberror StoreKeyError {
  InvalidApplication
  InvalidEntry
}

///|
/// An exact application key. The components cannot contain the separator.
#derive(Eq, Hash)
struct StoreKey {
  path : String
}

///|
fn key_part(text : String) -> Bool {
  !text.is_empty() &&
  text.length() <= 96 &&
  text.iter().all(c => c is ('a'..<='z' | '0'..<='9' | '-' | '_'))
}

///|
/// Use 1 to 96 lower-case ASCII letters, digits, hyphens or underscores
/// per component. Use an opaque generation reference, independent of a login.
pub fn StoreKey::parse(
  application~ : String,
  entry~ : String,
) -> StoreKey raise StoreKeyError {
  guard key_part(application) else { raise InvalidApplication }
  guard key_part(entry) else { raise InvalidEntry }
  { path: "moon-lander.device." + application + "." + entry, }
}

///|
/// The reserved name for an exact lookup by the selected provider.
pub fn StoreKey::name(self : StoreKey) -> String {
  self.path
}

///|
/// The caller can offer temporary use after either error. Never report a
/// failed write as a successful save, or a failed lookup as an empty result.
#derive(Eq, Debug)
pub(all) enum StoreError {
  Unavailable
  Failed
}

///|
/// A managed or platform store. A probe only reports presence. A read
/// returns None for a missing entry. Save replaces the exact entry, and
/// removal succeeds if it is already absent. Implementations must not
/// log credentials or select another store on failure.
pub(open) trait CredentialStore {
  fn contains(Self, StoreKey) -> Result[Bool, StoreError]
  fn read(Self, StoreKey) -> Result[Credential?, StoreError]
  fn save(Self, StoreKey, Credential) -> Result[Unit, StoreError]
  fn remove(Self, StoreKey) -> Result[Unit, StoreError]
}
