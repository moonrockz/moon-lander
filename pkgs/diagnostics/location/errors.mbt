///|
/// The rule that a location input broke.
#derive(Eq, Debug)
pub enum LocationRule {
  /// A logical location scheme is empty.
  EmptyScheme
  /// A logical location scheme does not start with an ASCII letter.
  SchemeMustStartWithLetter(Char)
  /// A logical location scheme contains a disallowed character.
  InvalidSchemeCharacter(Char)
  /// A logical location has zero path segments.
  EmptyLogicalPath
  /// A logical location path contains an empty segment.
  EmptyLogicalSegment
  /// A 0-based sequence or transcript entry index is below `0`.
  NegativeEntryIndex(Int32)
  /// A peer name is empty.
  EmptyPeerName
  /// A peer name contains an ASCII control character.
  ControlCharacterInPeerName(Char)
  /// A duplicate-field occurrence number is below `1`.
  NonPositiveOccurrence(Int32)
  /// A document path index is below `0`.
  NegativePathIndex(Int32)
}

///|
/// A location construction failure.
#derive(Eq, Debug)
pub suberror LocationError {
  /// The input broke the named location rule.
  InvalidLocation(input~ : String, rule~ : LocationRule)
}

///|
/// Describe the broken location rule for people.
pub fn LocationError::message(self : LocationError) -> String {
  let InvalidLocation(input~, rule~) = self
  let reason = match rule {
    EmptyScheme => "location scheme must not be empty"
    SchemeMustStartWithLetter(ch) =>
      "location scheme must start with an ASCII letter, found \{ch}"
    InvalidSchemeCharacter(ch) =>
      "location scheme contains disallowed character \{ch}"
    EmptyLogicalPath =>
      "logical location path must contain at least one segment"
    EmptyLogicalSegment => "logical location path segments must not be empty"
    NegativeEntryIndex(n) => "entry index \{n} must be at least 0"
    EmptyPeerName => "peer name must not be empty"
    ControlCharacterInPeerName(_) =>
      "peer name must not contain control characters"
    NonPositiveOccurrence(n) => "field occurrence \{n} must be at least 1"
    NegativePathIndex(n) => "path index \{n} must be at least 0"
  }
  "Invalid location \{input.escape()}: \{reason}"
}
