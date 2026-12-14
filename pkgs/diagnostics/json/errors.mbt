///|
/// The rule that a JSON, LSP, or SARIF payload broke.
#derive(Eq, Debug)
pub enum CodecRule {
  /// Raw text could not be parsed as JSON.
  InvalidJsonSyntax(String)
  /// Expected a JSON object.
  ExpectedObject
  /// Expected a JSON array.
  ExpectedArray
  /// Expected a JSON string.
  ExpectedString
  /// Expected a whole JSON integer.
  ExpectedInteger
  /// Expected a JSON boolean.
  ExpectedBoolean
  /// A required JSON field is missing.
  MissingField
  /// The payload declares an unsupported canonical `schema_version`.
  UnsupportedSchemaVersion(Int32)
  /// A tagged enum field holds an unknown variant name.
  UnknownVariant(String)
  /// A parsed JSON value violated a domain smart-constructor invariant.
  InvalidDomainValue(String)
  /// A SARIF tool name is empty.
  EmptyToolName
}

///|
/// A diagnostic codec encoding or decoding failure.
#derive(Eq, Debug)
pub suberror CodecError {
  /// The payload field broke the named codec rule.
  InvalidPayload(field~ : String, rule~ : CodecRule)
}

///|
/// Describe the broken codec rule for people.
pub fn CodecError::message(self : CodecError) -> String {
  let InvalidPayload(field~, rule~) = self
  let reason = match rule {
    InvalidJsonSyntax(detail) => "invalid JSON syntax: \{detail}"
    ExpectedObject => "expected a JSON object"
    ExpectedArray => "expected a JSON array"
    ExpectedString => "expected a JSON string"
    ExpectedInteger => "expected an integer"
    ExpectedBoolean => "expected a boolean"
    MissingField => "required field is missing"
    UnsupportedSchemaVersion(v) => "unsupported schema_version \{v}"
    UnknownVariant(v) => "unknown variant '\{v}'"
    InvalidDomainValue(detail) => detail
    EmptyToolName => "tool name must not be empty"
  }
  "Invalid diagnostic payload at '\{field}': \{reason}"
}
