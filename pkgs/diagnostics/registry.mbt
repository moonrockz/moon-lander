///|
/// Metadata describing a registered diagnostic code.
#derive(Eq, Debug)
pub struct CodeDescriptor {
  priv code : Code
  priv default_severity : Severity
  priv title : String
  priv description : String?
  priv documentation_uri : String?
  priv deprecated : Bool
}

///|
/// Construct a checked code descriptor, rejecting an empty `documentation_uri` when provided.
pub fn CodeDescriptor::new(
  code~ : Code,
  default_severity~ : Severity,
  title~ : String,
  description? : String,
  documentation_uri? : String,
  deprecated~ : Bool = false,
) -> CodeDescriptor raise DiagnosticError {
  if documentation_uri is Some(uri) && uri.is_empty() {
    raise InvalidDiagnostic(input=uri, rule=EmptyDocumentationUri)
  }
  { code, default_severity, title, description, documentation_uri, deprecated, }
}

///|
/// Return the registered diagnostic code.
pub fn CodeDescriptor::code(self : CodeDescriptor) -> Code {
  self.code
}

///|
/// Return the default severity for this code.
pub fn CodeDescriptor::default_severity(self : CodeDescriptor) -> Severity {
  self.default_severity
}

///|
/// Return the short rule title.
pub fn CodeDescriptor::title(self : CodeDescriptor) -> String {
  self.title
}

///|
/// Return the optional longer rule description.
pub fn CodeDescriptor::description(self : CodeDescriptor) -> String? {
  self.description
}

///|
/// Return the optional documentation URI (used by LSP `codeDescription.href` and SARIF `helpUri`).
pub fn CodeDescriptor::documentation_uri(self : CodeDescriptor) -> String? {
  self.documentation_uri
}

///|
/// Return whether this code is deprecated.
pub fn CodeDescriptor::is_deprecated(self : CodeDescriptor) -> Bool {
  self.deprecated
}

///|
/// An immutable registry of known diagnostic codes and their metadata.
#derive(Eq, Debug)
pub struct CodeRegistry {
  priv by_code : Map[Code, CodeDescriptor]
  priv ordered : ReadOnlyArray[CodeDescriptor]
}

///|
/// Create an empty `CodeRegistry`.
pub fn CodeRegistry::empty() -> CodeRegistry {
  { by_code: Map([]), ordered: [], }
}

///|
/// Register a new `CodeDescriptor`, returning a new registry and rejecting duplicate codes.
pub fn CodeRegistry::register(
  self : CodeRegistry,
  descriptor : CodeDescriptor,
) -> CodeRegistry raise DiagnosticError {
  if self.by_code.contains(descriptor.code) {
    raise InvalidDiagnostic(
      input=descriptor.code.as_str(),
      rule=DuplicateRegistryCode(descriptor.code.as_str()),
    )
  }
  let next_map : Map[Code, CodeDescriptor] = Map([])
  for k, v in self.by_code {
    next_map[k] = v
  }
  next_map[descriptor.code] = descriptor
  { by_code: next_map, ordered: append_readonly(self.ordered, descriptor), }
}

///|
/// Look up a descriptor by exact `Code`.
pub fn CodeRegistry::get(self : CodeRegistry, code : Code) -> CodeDescriptor? {
  self.by_code.get(code)
}

///|
/// Return true when `code` is registered.
pub fn CodeRegistry::contains(self : CodeRegistry, code : Code) -> Bool {
  self.by_code.contains(code)
}

///|
/// Return true when at least one registered code matches `rule`.
pub fn CodeRegistry::matches_any(
  self : CodeRegistry,
  rule : SuppressionRule,
) -> Bool {
  for desc in self.ordered {
    if rule.matches(desc.code) {
      return true
    }
  }
  false
}

///|
/// Return all registered descriptors in registration order.
pub fn CodeRegistry::descriptors(
  self : CodeRegistry,
) -> ReadOnlyArray[CodeDescriptor] {
  self.ordered
}

///|
/// Return the number of registered codes.
pub fn CodeRegistry::length(self : CodeRegistry) -> Int32 {
  self.ordered.length()
}
