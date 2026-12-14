///|
test "acceptance: end-to-end 5-repo parity across terminal, JSONL, LSP/MEP, and SARIF 2.1.0" {
  let id_gleam = @span.SourceId::parse("src/app.gleam")
  let id_smithy = @span.SourceId::parse("transcript.jsonl")
  let sources = @span.SourceMap::empty()
    .with_text(id_gleam, "pub fn main() {\n\tlet x = 界😀\n}\n")
    .with_text(id_smithy, "{\"jsonrpc\":\"2.0\",\"method\":\"ping\"}\n")

  // 1. Gleam-parser style byte span + codespan
  let gleam_diag = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("GL-PARSE-001"),
    severity=@diagnostics.Error,
    title="Unexpected character",
    message="Unexpected emoji token in expression",
    stage=@diagnostics.Stage::parse("gleam-parser"),
    primary=@location.Source(
      @location.SourceLocation::new(
        id_gleam,
        span=@location.Bytes(
          @span.ByteSpan::new(
            @span.ByteOffset::parse(28),
            @span.ByteOffset::parse(32),
          ),
        ),
      ),
    ),
  )

  // 2. Krueger style OutOfFuel machine detail + scalar column
  let krueger_diag = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("KR-PARSE-099"),
    severity=@diagnostics.Error,
    title="OUT OF FUEL",
    message="Parser fuel exhausted",
    primary=@location.Source(
      @location.SourceLocation::new(
        id_gleam,
        span=@location.LineCol(
          @span.LineColRange::point(
            @span.LineCol::new(
              @span.Line::parse(2),
              @span.Column::parse(11),
              unit=@span.Scalar,
            ),
          ),
        ),
      ),
    ),
  ).with_data(Json::object({ "detail": Json::string("OutOfFuel") }))

  // 3. Smithy transcript entry + Danger + suppression + TextEdit fix
  let smithy_src = @location.SourceLocation::new(
    id_smithy,
    span=@location.LineOnly(@span.Line::parse(1)),
  )
  let smithy_diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("SM-RPC.MissingId"),
      severity=@diagnostics.Danger,
      message="Request lacks 'id' member",
      primary=@location.Entry(
        @location.EntryLocation::new(
          @location.EntryIndex::zero(),
          role=@location.PeerName::parse("client"),
          source=smithy_src,
          nested=@location.DocumentPath(@location.DocumentLocation::new([])),
        ),
      ),
    )
    .with_suggestion(
      @diagnostics.Suggestion::new(
        message="Add request id",
        applicability=@diagnostics.MachineApplicable,
        edits=[
          @diagnostics.TextEdit::new(
            smithy_src,
            replacement="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}",
          ),
        ],
      ),
    )
    .with_suppression(
      @diagnostics.Suppression::new(
        @diagnostics.SuppressionRule::parse("SM-RPC.*"),
        reason="notification test",
      ),
    )

  let bag = @diagnostics.DiagnosticBag::from_array([
    gleam_diag, krueger_diag, smithy_diag,
  ])
  assert_true(bag.has_errors())
  assert_eq(bag.counts().error(), 2)
  assert_eq(bag.counts().suppressed(), 1)

  // Terminal rendering works without ANSI escapes when ColorMode::Never
  let term = @render.render_bag_codespan(bag, sources)
  assert_true(!term.contains("\u001b"))
  assert_true(term.contains("GL-PARSE-001"))
  assert_true(term.contains("KR-PARSE-099"))

  // JSONL streaming round-trip
  let jsonl = @diag_json.bag_to_jsonl(bag)
  assert_eq(@diag_json.diagnostics_from_jsonl(jsonl), bag.diagnostics())

  // LSP 3.17 / MEP round-trip preserves Danger + Suppression + OutOfFuel data
  for d in bag.diagnostics() {
    let lsp = @diag_json.to_lsp_json(d, sources)
    assert_eq(@diag_json.from_lsp_json(lsp), d)
  }

  // SARIF 2.1.0 emission covers all three findings
  let sarif = @diag_json.to_sarif_json(
    @diag_json.ToolInfo::new(name="moon-lander-diagnostics-test"),
    bag,
    sources,
  )
  guard sarif
    is { "version": "2.1.0", "runs": [{ "results": Array(results), .. }], .. } else {
    fail("invalid SARIF output")
  }
  assert_eq(results.length(), 3)
}
