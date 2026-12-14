///|
/// Five ordered diagnostic severities, from lowest (`Hint`) to highest (`Error`).
/// `Danger` sits below `Error` and above `Warning`: it represents a failing
/// diagnostic that policy may suppress, whereas `Error` is a hard failure.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum Severity {
  /// Editor hint or refactoring suggestion.
  Hint
  /// Informational note or diagnostic.
  Info
  /// Warning that does not fail validation by default.
  Warning
  /// Failing diagnostic by default that policy may suppress.
  Danger
  /// Hard error that always fails validation.
  Error
}

///|
/// Return true when this severity fails validation (`Error` or `Danger`).
pub fn Severity::is_failing(self : Severity) -> Bool {
  match self {
    Error | Danger => true
    Warning | Info | Hint => false
  }
}

///|
/// Return true when default policy permits suppressing this severity.
pub fn Severity::can_suppress(self : Severity) -> Bool {
  match self {
    Error => false
    Danger | Warning | Info | Hint => true
  }
}

///|
/// Parse a canonical severity name (case-insensitive).
pub fn Severity::parse(text : String) -> Severity? {
  match text.to_lower() {
    "error" => Some(Error)
    "danger" => Some(Danger)
    "warning" | "warn" => Some(Warning)
    "info" | "information" | "note" => Some(Info)
    "hint" => Some(Hint)
    _ => None
  }
}

///|
pub impl Show for Severity with fn output(self, logger) {
  logger.write_string(
    match self {
      Error => "error"
      Danger => "danger"
      Warning => "warning"
      Info => "info"
      Hint => "hint"
    },
  )
}

///|
pub extend Severity with Show::{to_string}

///|
/// Where a suppression decision originated.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum SuppressionOrigin {
  /// Suppressed inline in source text (for example via trait or comment).
  Inline
  /// Suppressed by user or project configuration.
  Config
  /// Suppressed programmatically by a policy rule.
  Policy
}

///|
pub impl Show for SuppressionOrigin with fn output(self, logger) {
  logger.write_string(
    match self {
      Inline => "inline"
      Config => "config"
      Policy => "policy"
    },
  )
}

///|
pub extend SuppressionOrigin with Show::{to_string}

///|
/// Orthogonal suppression metadata attached to a `Diagnostic` without overwriting
/// its original `Severity`.
#derive(Eq, Compare, Hash, Debug)
pub struct Suppression {
  priv rule : SuppressionRule
  priv origin : SuppressionOrigin
  priv reason : String?
}

///|
/// Construct an immutable suppression record.
pub fn Suppression::new(
  rule : SuppressionRule,
  origin~ : SuppressionOrigin = Policy,
  reason? : String,
) -> Suppression {
  { rule, origin, reason, }
}

///|
/// Return the rule that matched and suppressed the diagnostic.
pub fn Suppression::rule(self : Suppression) -> SuppressionRule {
  self.rule
}

///|
/// Return the origin of this suppression.
pub fn Suppression::origin(self : Suppression) -> SuppressionOrigin {
  self.origin
}

///|
/// Return the optional human-readable justification for this suppression.
pub fn Suppression::reason(self : Suppression) -> String? {
  self.reason
}
