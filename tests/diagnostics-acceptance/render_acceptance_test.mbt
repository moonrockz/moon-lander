///|
test "acceptance: Moonspec undefined step renders snippet and NO_COLOR safe output" {
  let id = @span.SourceId::parse("features/login.feature")
  let sources = @span.SourceMap::empty().with_text(
    id, "Feature: Login\n  Scenario: Sign in\n    Given an active user\n",
  )
  let diag = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("MS-STEP-001"),
    severity=@diagnostics.Error,
    title="Undefined step",
    message="No step definition matches 'Given an active user'",
    primary=@location.Source(
      @location.SourceLocation::new(
        id,
        span=@location.LineOnly(@span.Line::parse(3)),
      ),
    ),
  ).with_suggestion(
    @diagnostics.Suggestion::new(
      message="Add a step definition",
      applicability=@diagnostics.HasPlaceholders,
      snippet="given(\"an active user\", fn(world) { ... })",
    ),
  )

  let plain = @render.render_codespan(
    diag,
    sources,
    config=@render.RenderConfig::default().with_color(@render.Never),
  )
  assert_true(!plain.contains("\u001b"))
  assert_true(plain.contains("features/login.feature:3:1"))
  assert_true(plain.contains("given(\"an active user\""))
}
