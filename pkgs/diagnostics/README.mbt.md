# moonrockz/moon-lander-diagnostics

Shared zero-dependency diagnostics for Moon-Lander and the moonrockz ecosystem.

```mbt check
///|
test "build, suppress, and collect diagnostics" {
  let code = @diagnostics.Code::parse("SM-MODEL.Breaking")
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code~,
      default_severity=@diagnostics.Danger,
      title="Breaking model change",
    ),
  )
  let policy = @diagnostics.SuppressionPolicy::empty().with_suppression(
    @diagnostics.SuppressionRule::parse("SM-MODEL.*"),
    reason="scheduled migration",
  )
  let diag = @diagnostics.Diagnostic::new(
    code~,
    severity=@diagnostics.Danger,
    message="Removed field 'legacyId'",
  )
  let outcome = policy.apply([diag], registry=reg)
  assert_eq(outcome.policy_diagnostics().length(), 0)
  let updated = outcome.diagnostics()[0]
  assert_eq(updated.severity(), @diagnostics.Danger)
  assert_true(updated.is_suppressed())
  let bag = @diagnostics.DiagnosticBag::from_array(outcome.diagnostics())
  assert_true(!bag.has_errors())
  assert_eq(bag.counts().suppressed(), 1)
}
```
