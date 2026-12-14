///|
/// The rule that a diagnostic, code, registry, bag, or policy input broke.
#derive(Eq, Debug)
pub enum DiagnosticRule {
  /// A diagnostic code string is empty.
  EmptyCode
  /// A diagnostic code starts with a separator (`.` or `-`).
  LeadingSeparator(Char)
  /// A diagnostic code ends with a separator (`.` or `-`).
  TrailingSeparator(Char)
  /// A diagnostic code contains two consecutive separators.
  ConsecutiveSeparator
  /// A diagnostic code contains a disallowed character.
  InvalidCodeCharacter(Char)
  /// A suppression rule pattern is empty.
  EmptySuppressionRule
  /// A wildcard `*` appears anywhere other than a trailing `.*` or `-*`.
  InvalidWildcardPlacement
  /// A stage name is empty.
  EmptyStage
  /// A stage name contains an ASCII control character.
  ControlCharacterInStage(Char)
  /// A bag count limit is below `1`.
  NonPositiveBagLimit(Int32)
  /// A reconstructed bag has a negative dropped diagnostic count.
  NegativeDroppedCount(Int32)
  /// A reconstructed bag reports dropped diagnostics without a capacity limit.
  DroppedWithoutLimit(Int32)
  /// A reconstructed bag has more retained diagnostics than its configured limit.
  ItemsExceedBagLimit(count~ : Int32, limit~ : Int32)
  /// A reconstructed bag reports dropped failing diagnostics when `dropped_count` is `0`.
  DroppedErrorsWithoutDrops
  /// A documentation URI is empty.
  EmptyDocumentationUri
  /// A code was registered twice in the same `CodeRegistry`.
  DuplicateRegistryCode(String)
  /// A severity override attempted to downgrade a diagnostic under upgrade-only policy.
  DowngradeNotAllowed(from~ : Severity, to~ : Severity)
}

///|
/// A diagnostic construction or policy evaluation failure.
#derive(Eq, Debug)
pub suberror DiagnosticError {
  /// The input broke the named diagnostic rule.
  InvalidDiagnostic(input~ : String, rule~ : DiagnosticRule)
}

///|
/// Describe the broken diagnostic rule for people.
pub fn DiagnosticError::message(self : DiagnosticError) -> String {
  let InvalidDiagnostic(input~, rule~) = self
  let reason = match rule {
    EmptyCode => "diagnostic code must not be empty"
    LeadingSeparator(ch) => "diagnostic code must not start with '\{ch}'"
    TrailingSeparator(ch) => "diagnostic code must not end with '\{ch}'"
    ConsecutiveSeparator =>
      "diagnostic code must not contain consecutive separators"
    InvalidCodeCharacter(ch) =>
      "diagnostic code contains disallowed character '\{ch}'"
    EmptySuppressionRule => "suppression rule must not be empty"
    InvalidWildcardPlacement =>
      "wildcard '*' is allowed only as a trailing '.*' or '-*'"
    EmptyStage => "stage name must not be empty"
    ControlCharacterInStage(_) =>
      "stage name must not contain control characters"
    NonPositiveBagLimit(n) => "diagnostic bag limit \{n} must be at least 1"
    NegativeDroppedCount(n) =>
      "diagnostic bag dropped count \{n} must not be negative"
    DroppedWithoutLimit(n) =>
      "unlimited diagnostic bag cannot record \{n} dropped diagnostics"
    ItemsExceedBagLimit(count~, limit~) =>
      "diagnostic bag retains \{count} items, exceeding limit \{limit}"
    DroppedErrorsWithoutDrops =>
      "diagnostic bag cannot record dropped errors when dropped_count is 0"
    EmptyDocumentationUri => "documentation URI must not be empty"
    DuplicateRegistryCode(code) => "code '\{code}' is already registered"
    DowngradeNotAllowed(from~, to~) =>
      "cannot downgrade severity from \{from} to \{to} under upgrade-only policy"
  }
  "Invalid diagnostic input \{input.escape()}: \{reason}"
}
