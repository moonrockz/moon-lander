///|
test "Code parses hyphen and dot formats and rejects invalid syntax" {
  for
    valid in [
      "SM-SCAN-001", "KR-PARSE-012", "GL-PARSE-001", "morphir.naming.collision",
      "EmitEachSelector.Unused", "E001", "a_b-1.2",
    ] {
    let code = @diagnostics.Code::parse(valid)
    assert_eq(code.as_str(), valid)
    assert_eq(code.to_string(), valid)
  }

  try @diagnostics.Code::parse("") catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.EmptyCode, ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyCode")
  }
  try @diagnostics.Code::parse(".bad") catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.LeadingSeparator('.'), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected LeadingSeparator")
  }
  try @diagnostics.Code::parse("bad-") catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.TrailingSeparator('-'), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected TrailingSeparator")
  }
  try @diagnostics.Code::parse("a..b") catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.ConsecutiveSeparator, ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected ConsecutiveSeparator")
  }
  try @diagnostics.Code::parse("bad code") catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.InvalidCodeCharacter(' '),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected InvalidCodeCharacter")
  }
}

///|
test "SuppressionRule matches hierarchical namespaces without false character prefixes" {
  let exact = @diagnostics.SuppressionRule::parse("EmitEachSelector")
  let dot_wild = @diagnostics.SuppressionRule::parse("EmitEachSelector.*")
  let dash_wild = @diagnostics.SuppressionRule::parse("SM-SCAN-*")
  assert_true(!exact.is_wildcard())
  assert_true(dot_wild.is_wildcard())
  assert_true(dash_wild.is_wildcard())

  let c_exact = @diagnostics.Code::parse("EmitEachSelector")
  let c_child = @diagnostics.Code::parse("EmitEachSelector.Unused")
  let c_sibling = @diagnostics.Code::parse("EmitEachSelectorExtra")
  let c_scan = @diagnostics.Code::parse("SM-SCAN-001")
  let c_parse = @diagnostics.Code::parse("SM-PARSE-001")

  assert_true(exact.matches(c_exact))
  assert_true(exact.matches(c_child))
  assert_true(!exact.matches(c_sibling))
  assert_true(dot_wild.matches(c_exact))
  assert_true(dot_wild.matches(c_child))
  assert_true(!dot_wild.matches(c_sibling))
  assert_true(dash_wild.matches(c_scan))
  assert_true(!dash_wild.matches(c_parse))

  try @diagnostics.SuppressionRule::parse("SM.*.001") catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.InvalidWildcardPlacement,
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected InvalidWildcardPlacement")
  }
}

///|
test "Severity ordering and orthogonal Suppression preserve original severity" {
  assert_true(@diagnostics.Error > @diagnostics.Danger)
  assert_true(@diagnostics.Danger > @diagnostics.Warning)
  assert_true(@diagnostics.Warning > @diagnostics.Info)
  assert_true(@diagnostics.Info > @diagnostics.Hint)
  assert_true(@diagnostics.Error.is_failing())
  assert_true(@diagnostics.Danger.is_failing())
  assert_true(!@diagnostics.Warning.is_failing())
  assert_true(!@diagnostics.Error.can_suppress())
  assert_true(@diagnostics.Danger.can_suppress())

  let rule = @diagnostics.SuppressionRule::parse("SM-MODEL.*")
  let sup = @diagnostics.Suppression::new(
    rule,
    origin=@diagnostics.Inline,
    reason="acknowledged breaking change",
  )
  let base = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("SM-MODEL.Breaking"),
    severity=@diagnostics.Danger,
    message="field removed",
  )
  let suppressed = base.with_suppression(sup)
  assert_true(!base.is_suppressed())
  assert_true(base.is_active_error())
  assert_true(suppressed.is_suppressed())
  assert_true(!suppressed.is_active_error())
  assert_eq(suppressed.severity(), @diagnostics.Danger)
  assert_eq(
    suppressed.suppression().unwrap().reason(),
    Some("acknowledged breaking change"),
  )
}

///|
test "Diagnostic fluent builders keep earlier values immutable" {
  let id = @span.SourceId::parse("a.mbt")
  let src = @location.SourceLocation::new(
    id,
    span=@location.LineOnly(@span.Line::parse(3)),
  )
  let edit = @diagnostics.TextEdit::new(src, replacement="let x = 1")
  let suggestion = @diagnostics.Suggestion::new(
    message="bind x",
    applicability=@diagnostics.MachineApplicable,
    edits=[edit],
    snippet="let x = 1",
  )
  let d0 = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("GL-PARSE-001"),
    severity=@diagnostics.Error,
    message="unexpected token",
  )
  let d1 = d0
    .with_title("Syntax error")
    .with_stage(@diagnostics.Stage::parse("gleam-parser"))
    .with_primary(@location.Source(src))
    .with_label(
      @diagnostics.Label::primary(@location.Source(src), message="here"),
    )
    .with_note("expected expression")
    .with_help("add a value")
    .with_example("let x = 1")
    .with_suggestion(suggestion)
    .with_data(Json::object({ "fuel": Json::number(0.0) }))

  assert_eq(d0.title(), "")
  assert_eq(d0.labels().length(), 0)
  assert_eq(d0.notes().length(), 0)
  assert_eq(d0.suggestions().length(), 0)
  assert_eq(d0.data(), None)
  assert_eq(d1.title(), "Syntax error")
  assert_eq(d1.labels().length(), 1)
  assert_eq(d1.notes(), ["expected expression"])
  assert_eq(d1.help(), ["add a value"])
  assert_eq(d1.examples(), ["let x = 1"])
  assert_eq(d1.suggestions().length(), 1)
  assert_true(d1.data() is Some(_))
}

///|
test "DiagnosticBag enforces limits, tracks completeness, errors, counts, sorting, and dedup" {
  try @diagnostics.BagLimit::max_count(0) catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.NonPositiveBagLimit(0), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveBagLimit")
  }

  let w = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("W-1"),
    severity=@diagnostics.Warning,
    message="warn",
  )
  let e = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("E-1"),
    severity=@diagnostics.Error,
    message="err",
  )
  let bag = @diagnostics.DiagnosticBag::empty(
    limit=@diagnostics.BagLimit::max_count(3),
  ).push_all([w, w, w, w, e])
  assert_eq(bag.length(), 3)
  assert_eq(bag.dropped_count(), 2)
  assert_eq(bag.is_complete(), false)
  // Even though `e` was dropped, `has_errors()` stays true!
  assert_true(bag.has_errors())
  assert_eq(bag.counts().warning(), 3)

  let deduped = bag.dedup_by(d => d.code().as_str())
  assert_eq(deduped.length(), 1)
}

///|
test "CodeRegistry and SuppressionPolicy enforce upgrade-only overrides and flag unknown codes" {
  let c1 = @diagnostics.Code::parse("morphir.naming.collision")
  let c2 = @diagnostics.Code::parse("SM-MODEL.Breaking")
  let reg = @diagnostics.CodeRegistry::empty()
    .register(
      @diagnostics.CodeDescriptor::new(
        code=c1,
        default_severity=@diagnostics.Warning,
        title="Name collision",
        documentation_uri="https://example.invalid/morphir.naming.collision",
      ),
    )
    .register(
      @diagnostics.CodeDescriptor::new(
        code=c2,
        default_severity=@diagnostics.Danger,
        title="Breaking change",
      ),
    )

  // Duplicate registration fails
  try
    reg.register(
      @diagnostics.CodeDescriptor::new(
        code=c1,
        default_severity=@diagnostics.Warning,
        title="dup",
      ),
    )
  catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.DuplicateRegistryCode("morphir.naming.collision"),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected DuplicateRegistryCode")
  }

  // Upgrade Warning -> Error and suppress Danger while flagging an unknown suppression code
  let policy = @diagnostics.SuppressionPolicy::empty()
    .with_severity_override(
      @diagnostics.SuppressionRule::parse("morphir.naming.*"),
      @diagnostics.Error,
    )
    .with_suppression(
      @diagnostics.SuppressionRule::parse("SM-MODEL.*"),
      reason="approved",
    )
    .with_suppression(@diagnostics.SuppressionRule::parse("morphir.typo.code"))

  let d1 = @diagnostics.Diagnostic::new(
    code=c1,
    severity=@diagnostics.Warning,
    message="collision",
  )
  let d2 = @diagnostics.Diagnostic::new(
    code=c2,
    severity=@diagnostics.Danger,
    message="breaking",
  )
  let outcome = policy.apply([d1, d2], registry=reg)
  assert_eq(outcome.diagnostics()[0].severity(), @diagnostics.Error)
  assert_true(!outcome.diagnostics()[0].is_suppressed())
  assert_eq(outcome.diagnostics()[1].severity(), @diagnostics.Danger)
  assert_true(outcome.diagnostics()[1].is_suppressed())
  assert_eq(outcome.policy_diagnostics().length(), 1)
  assert_eq(
    outcome.policy_diagnostics()[0].code().as_str(),
    "diagnostics.policy.unknown-code",
  )

  // Attempting to downgrade Error -> Warning under default policy raises DowngradeNotAllowed
  let downgrade_policy = @diagnostics.SuppressionPolicy::empty().with_severity_override(
    @diagnostics.SuppressionRule::parse("morphir.naming.*"),
    @diagnostics.Warning,
  )
  let err_diag = @diagnostics.Diagnostic::new(
    code=c1,
    severity=@diagnostics.Error,
    message="hard error",
  )
  try downgrade_policy.apply_one(err_diag) catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.DowngradeNotAllowed(
        from=@diagnostics.Error,
        to=@diagnostics.Warning,
      ),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected DowngradeNotAllowed")
  }
}

///|
test "Diagnostic with_data and data defensively deep-copy mutable JSON containers" {
  let code = @diagnostics.Code::parse("E-DATA")
  let inner_arr : Array[Json] = [Json::string("a")]
  let inner_obj : Map[String, Json] = {
    "items": Json::array(inner_arr),
    "count": Json::number(1.0),
  }
  let diag = @diagnostics.Diagnostic::new(
    code~,
    severity=@diagnostics.Error,
    message="with metadata",
  ).with_data(Json::object(inner_obj))
  let bag = @diagnostics.DiagnosticBag::from_array([diag])

  // Mutating original containers after ingress must not alter diag or bag
  inner_arr.push(Json::string("mutated-in"))
  inner_obj["count"] = Json::number(99.0)

  guard diag.data()
    is Some(
      Object(
        { "items": Array(out_arr), "count": Number(1.0, ..), .. } as out_obj,
      ),
    ) else {
    fail("ingress mutation leaked into Diagnostic::data()")
  }
  assert_eq(out_arr.length(), 1)

  // Mutating returned containers after egress must not alter diag or bag
  out_arr.push(Json::string("mutated-out"))
  out_obj["count"] = Json::number(42.0)

  guard bag.diagnostics()[0].data()
    is Some(Object({ "items": Array(check_arr), "count": Number(1.0, ..), .. })) else {
    fail("egress mutation leaked into DiagnosticBag")
  }
  assert_eq(check_arr.length(), 1)
}

///|
test "DiagnosticBag::from_parts enforces truncation and dropped-error invariants" {
  let code = @diagnostics.Code::parse("E-BAG")
  let warn = @diagnostics.Diagnostic::new(
    code~,
    severity=@diagnostics.Warning,
    message="warn",
  )
  let limit1 = @diagnostics.BagLimit::max_count(1)

  // Valid reconstruction: 1 retained warning, 1 dropped failing diagnostic
  let bag = @diagnostics.DiagnosticBag::from_parts(
    [warn],
    limit=limit1,
    dropped_count=1,
    dropped_errors=true,
  )
  assert_eq(bag.dropped_count(), 1)
  assert_true(!bag.is_complete())
  assert_true(bag.has_errors())
  assert_true(bag.has_dropped_errors())

  // Negative dropped_count rejected
  try
    @diagnostics.DiagnosticBag::from_parts(
      [warn],
      limit=limit1,
      dropped_count=-1,
    )
  catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.NegativeDroppedCount(-1),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeDroppedCount")
  }

  // Dropped items without limit rejected
  try @diagnostics.DiagnosticBag::from_parts([warn], dropped_count=1) catch {
    @diagnostics.InvalidDiagnostic(rule=@diagnostics.DroppedWithoutLimit(1), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected DroppedWithoutLimit")
  }

  // Retained items exceeding limit rejected
  try @diagnostics.DiagnosticBag::from_parts([warn, warn], limit=limit1) catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.ItemsExceedBagLimit(count=2, limit=1),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected ItemsExceedBagLimit")
  }

  // dropped_errors=true when dropped_count==0 rejected
  try
    @diagnostics.DiagnosticBag::from_parts(
      [warn],
      limit=limit1,
      dropped_count=0,
      dropped_errors=true,
    )
  catch {
    @diagnostics.InvalidDiagnostic(
      rule=@diagnostics.DroppedErrorsWithoutDrops,
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected DroppedErrorsWithoutDrops")
  }
}
