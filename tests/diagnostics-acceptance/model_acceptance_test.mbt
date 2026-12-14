///|
test "acceptance: Smithy transcript finding with hierarchical suppression and upgrade-only overrides" {
  let id = @span.SourceId::parse("session.jsonl")
  let src = @location.SourceLocation::new(
    id,
    span=@location.LineOnly(@span.Line::parse(42)),
  )
  let payload = @location.DocumentLocation::new([
    @location.Field(name="params", occurrence=None),
    @location.Field(
      name="items",
      occurrence=Some(@location.Occurrence::parse(2)),
    ),
  ])
  let primary = @location.Entry(
    @location.EntryLocation::new(
      @location.EntryIndex::parse(3),
      role=@location.PeerName::parse("client"),
      source=src,
      nested=@location.DocumentPath(payload),
    ),
  )
  let related = @location.Entry(
    @location.EntryLocation::new(@location.EntryIndex::parse(1)),
  )
  let code = @diagnostics.Code::parse("SM-RPC.Payload.DuplicateField")
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code~,
      default_severity=@diagnostics.Danger,
      title="Duplicate JSON-RPC payload field",
    ),
  )
  let diag = @diagnostics.Diagnostic::new(
      code~,
      severity=@diagnostics.Danger,
      title="Duplicate payload field",
      message="Field 'items' appears twice in request payload",
      stage=@diagnostics.Stage::parse("smithy-rpc"),
      primary~,
    )
    .with_label(
      @diagnostics.Label::secondary(related, message="first seen in request"),
    )
    .with_help("Remove the duplicate 'items' member")

  let policy = @diagnostics.SuppressionPolicy::empty().with_suppression(
    @diagnostics.SuppressionRule::parse("SM-RPC.Payload.*"),
    origin=@diagnostics.Config,
    reason="legacy client fixture",
  )
  let outcome = policy.apply([diag], registry=reg)
  assert_eq(outcome.policy_diagnostics().length(), 0)
  let suppressed = outcome.diagnostics()[0]
  assert_eq(suppressed.severity(), @diagnostics.Danger)
  assert_true(suppressed.is_suppressed())
  assert_eq(
    suppressed.effective_primary().unwrap().summary(),
    "entry #3 (client) at session.jsonl:42 -> /params/items",
  )
}

///|
test "acceptance: Morphir unknown suppression code and strict_naming promotion" {
  let naming_code = @diagnostics.Code::parse("morphir.naming.collision")
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code=naming_code,
      default_severity=@diagnostics.Warning,
      title="Naming collision",
    ),
  )
  let policy = @diagnostics.SuppressionPolicy::empty()
    .with_promotion(from=@diagnostics.Warning, to=@diagnostics.Error)
    .with_suppression(
      @diagnostics.SuppressionRule::parse("morphir.unknown.code"),
    )

  let logical = @location.LogicalLocation::new(
    @location.LocationScheme::parse("morphir-ir"),
    ["Acme", "Finance", "Account"],
  )
  let d = @diagnostics.Diagnostic::new(
    code=naming_code,
    severity=@diagnostics.Warning,
    message="Allocated name collides with sibling symbol",
    primary=@location.Logical(logical),
  ).with_data(
    Json::object({
      "owner": Json::string("Acme.Finance"),
      "original": Json::string("account"),
      "allocated": Json::string("account_1"),
    }),
  )
  let outcome = policy.apply([d], registry=reg)
  assert_eq(outcome.diagnostics()[0].severity(), @diagnostics.Error)
  assert_eq(outcome.policy_diagnostics().length(), 1)
  assert_eq(
    outcome.policy_diagnostics()[0].code().as_str(),
    "diagnostics.policy.unknown-code",
  )
}
