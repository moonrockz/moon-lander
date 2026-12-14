///|
/// A configured suppression rule entry inside a `SuppressionPolicy`.
#derive(Eq, Debug)
pub struct SuppressionEntry {
  priv rule : SuppressionRule
  priv origin : SuppressionOrigin
  priv reason : String?
}

///|
/// Return the suppression rule.
pub fn SuppressionEntry::rule(self : SuppressionEntry) -> SuppressionRule {
  self.rule
}

///|
/// Return the suppression origin.
pub fn SuppressionEntry::origin(self : SuppressionEntry) -> SuppressionOrigin {
  self.origin
}

///|
/// Return the optional justification reason.
pub fn SuppressionEntry::reason(self : SuppressionEntry) -> String? {
  self.reason
}

///|
/// A configured severity override rule targeting matching diagnostic codes.
#derive(Eq, Debug)
pub struct SeverityOverride {
  priv rule : SuppressionRule
  priv target : Severity
}

///|
/// Return the override rule.
pub fn SeverityOverride::rule(self : SeverityOverride) -> SuppressionRule {
  self.rule
}

///|
/// Return the target severity.
pub fn SeverityOverride::target(self : SeverityOverride) -> Severity {
  self.target
}

///|
/// A configured level-wide severity promotion (for example `Warning -> Error`).
#derive(Eq, Debug)
pub struct SeverityPromotion {
  priv from : Severity
  priv to : Severity
}

///|
/// Return the source severity of this promotion.
pub fn SeverityPromotion::from(self : SeverityPromotion) -> Severity {
  self.from
}

///|
/// Return the destination severity of this promotion.
pub fn SeverityPromotion::to(self : SeverityPromotion) -> Severity {
  self.to
}

///|
/// The deterministic result of applying a `SuppressionPolicy` to diagnostics.
#derive(Eq, Debug)
pub struct PolicyOutcome {
  priv diagnostics : ReadOnlyArray[Diagnostic]
  priv policy_diagnostics : ReadOnlyArray[Diagnostic]
}

///|
/// Return the transformed input diagnostics.
pub fn PolicyOutcome::diagnostics(
  self : PolicyOutcome,
) -> ReadOnlyArray[Diagnostic] {
  self.diagnostics
}

///|
/// Return any diagnostics emitted while validating policy rules against a `CodeRegistry`.
pub fn PolicyOutcome::policy_diagnostics(
  self : PolicyOutcome,
) -> ReadOnlyArray[Diagnostic] {
  self.policy_diagnostics
}

///|
/// Pure suppression and severity-override policy engine.
/// By default, overrides are upgrade-only (`allow_downgrade = false`) and
/// hard `Error` diagnostics are never suppressed (`allow_suppress_error = false`).
#derive(Eq, Debug)
pub struct SuppressionPolicy {
  priv suppressions : ReadOnlyArray[SuppressionEntry]
  priv overrides : ReadOnlyArray[SeverityOverride]
  priv promotions : ReadOnlyArray[SeverityPromotion]
  priv allow_downgrade : Bool
  priv allow_suppress_error : Bool
}

///|
/// Create an empty policy with safe defaults (upgrade-only overrides, errors non-suppressible).
pub fn SuppressionPolicy::empty(
  allow_downgrade~ : Bool = false,
  allow_suppress_error~ : Bool = false,
) -> SuppressionPolicy {
  {
    suppressions: [],
    overrides: [],
    promotions: [],
    allow_downgrade,
    allow_suppress_error,
  }
}

///|
/// Return a new policy with one suppression rule added.
pub fn SuppressionPolicy::with_suppression(
  self : SuppressionPolicy,
  rule : SuppressionRule,
  origin~ : SuppressionOrigin = Config,
  reason? : String,
) -> SuppressionPolicy {
  let entry : SuppressionEntry = { rule, origin, reason, }
  { ..self, suppressions: append_readonly(self.suppressions, entry), }
}

///|
/// Return a new policy with one code-targeted severity override added.
pub fn SuppressionPolicy::with_severity_override(
  self : SuppressionPolicy,
  rule : SuppressionRule,
  target : Severity,
) -> SuppressionPolicy {
  let ov : SeverityOverride = { rule, target, }
  { ..self, overrides: append_readonly(self.overrides, ov), }
}

///|
/// Return a new policy promoting all diagnostics at `from` severity to `to`
/// (raising `DowngradeNotAllowed` if `to < from` and `allow_downgrade` is false).
pub fn SuppressionPolicy::with_promotion(
  self : SuppressionPolicy,
  from~ : Severity,
  to~ : Severity,
) -> SuppressionPolicy raise DiagnosticError {
  if !self.allow_downgrade && to < from {
    raise InvalidDiagnostic(
      input="\{from}->\{to}",
      rule=DowngradeNotAllowed(from~, to~),
    )
  }
  let promo : SeverityPromotion = { from, to, }
  { ..self, promotions: append_readonly(self.promotions, promo), }
}

///|
/// Return all configured suppression entries.
pub fn SuppressionPolicy::suppressions(
  self : SuppressionPolicy,
) -> ReadOnlyArray[SuppressionEntry] {
  self.suppressions
}

///|
/// Return all configured severity overrides.
pub fn SuppressionPolicy::overrides(
  self : SuppressionPolicy,
) -> ReadOnlyArray[SeverityOverride] {
  self.overrides
}

///|
fn unknown_policy_code_diagnostic(
  pattern : String,
  kind : String,
) -> Diagnostic {
  let code : Code = { text: "diagnostics.policy.unknown-code", }
  let stage : Stage = { text: "diagnostics-policy", }
  Diagnostic::new(
    code~,
    severity=Warning,
    title="Unknown diagnostic code in policy",
    message="Unknown diagnostic code or namespace '\{pattern}' in \{kind} configuration",
    stage~,
  ).with_data(
    Json::object({
      "pattern": Json::string(pattern),
      "kind": Json::string(kind),
    }),
  )
}

///|
/// Validate every suppression and override rule in this policy against `registry`,
/// returning a diagnostic for each rule that matches no registered code.
pub fn SuppressionPolicy::validate_against(
  self : SuppressionPolicy,
  registry : CodeRegistry,
) -> ReadOnlyArray[Diagnostic] {
  let out : Array[Diagnostic] = []
  for entry in self.suppressions {
    if !registry.matches_any(entry.rule) {
      out.push(
        unknown_policy_code_diagnostic(entry.rule.pattern(), "suppression"),
      )
    }
  }
  for ov in self.overrides {
    if !registry.matches_any(ov.rule) {
      out.push(
        unknown_policy_code_diagnostic(ov.rule.pattern(), "severity-override"),
      )
    }
  }
  ReadOnlyArray::from_array(out)
}

///|
/// Apply this policy to a single diagnostic.
/// Overrides and promotions run first (enforcing upgrade-only unless `allow_downgrade`
/// is enabled), followed by matching suppression rules (preserving original severity).
pub fn SuppressionPolicy::apply_one(
  self : SuppressionPolicy,
  diagnostic : Diagnostic,
) -> Diagnostic raise DiagnosticError {
  let mut current = diagnostic
  for promo in self.promotions {
    if current.severity == promo.from {
      if !self.allow_downgrade && promo.to < current.severity {
        raise InvalidDiagnostic(
          input=current.code.as_str(),
          rule=DowngradeNotAllowed(from=current.severity, to=promo.to),
        )
      }
      current = current.with_severity(promo.to)
    }
  }
  for ov in self.overrides {
    if ov.rule.matches(current.code) {
      if !self.allow_downgrade && ov.target < current.severity {
        raise InvalidDiagnostic(
          input=ov.rule.pattern(),
          rule=DowngradeNotAllowed(from=current.severity, to=ov.target),
        )
      }
      current = current.with_severity(ov.target)
    }
  }
  if !current.is_suppressed() {
    for entry in self.suppressions {
      if entry.rule.matches(current.code) {
        if current.severity.can_suppress() || self.allow_suppress_error {
          let sup = match entry.reason {
            Some(reason) =>
              Suppression::new(entry.rule, origin=entry.origin, reason~)
            None => Suppression::new(entry.rule, origin=entry.origin)
          }
          current = current.with_suppression(sup)
          break
        }
      }
    }
  }
  current
}

///|
/// Apply this policy to a list of diagnostics, optionally validating policy rules
/// against `registry` and returning any unknown-code diagnostics alongside results.
pub fn SuppressionPolicy::apply(
  self : SuppressionPolicy,
  diagnostics : ReadOnlyArray[Diagnostic],
  registry? : CodeRegistry,
) -> PolicyOutcome raise DiagnosticError {
  let policy_diagnostics : ReadOnlyArray[Diagnostic] = match registry {
    Some(reg) => self.validate_against(reg)
    None => []
  }
  let out : Array[Diagnostic] = []
  for diag in diagnostics {
    out.push(self.apply_one(diag))
  }
  { diagnostics: ReadOnlyArray::from_array(out), policy_diagnostics, }
}
