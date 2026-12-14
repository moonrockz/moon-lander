///|
/// Property law: seed=0xD1A60004, cases=40.
/// Canonical JSON, JSONL, and lossless MEP LSP codecs round-trip every generated
/// Diagnostic across all 5 Severity levels, all 5 Location variants, optional
/// Suppression, Suggestion, and Json data.
test "law: canonical JSON, JSONL, and MEP LSP round-trip diagnostics losslessly" {
  let rng = Rng::new(0xD1A60004U)
  let severities : ReadOnlyArray[@diagnostics.Severity] = [
    @diagnostics.Hint,
    @diagnostics.Info,
    @diagnostics.Warning,
    @diagnostics.Danger,
    @diagnostics.Error,
  ]
  let codes : ReadOnlyArray[String] = [
    "SM-SCAN-001", "KR-PARSE-012", "GL-PARSE-001", "morphir.naming.collision", "EmitEachSelector.Unused",
  ]
  let sid = @span.SourceId::parse("law.mbt")
  let sources = @span.SourceMap::empty().with_text(sid, "a界😀\nline two\n")

  for i in 0..<40 {
    let code = @diagnostics.Code::parse(codes[rng.next_int(codes.length())])
    let sev = severities[rng.next_int(severities.length())]
    let src_loc = @location.SourceLocation::new(
      sid,
      span=@location.Bytes(
        @span.ByteSpan::new(
          @span.ByteOffset::parse(0),
          @span.ByteOffset::parse(rng.next_int(8) + 1),
        ),
      ),
    )
    let loc : @location.Location = match i % 5 {
      0 => @location.Source(src_loc)
      1 =>
        @location.DocumentPath(
          @location.DocumentLocation::new(
            [
              @location.Field(name="f/\{i}", occurrence=None),
              @location.Index(@location.PathIndex::parse(i % 4)),
            ],
            complete=i % 2 == 0,
          ),
        )
      2 =>
        @location.Logical(
          @location.LogicalLocation::new(
            @location.LocationScheme::parse("morphir-ir"),
            ["Pkg", "Node\{i}"],
          ),
        )
      3 =>
        @location.Entry(
          @location.EntryLocation::new(
            @location.EntryIndex::parse(i),
            role=@location.PeerName::parse("peer"),
            source=src_loc,
          ),
        )
      _ =>
        @location.Composite(
          primary=@location.Source(src_loc),
          context=@location.Logical(
            @location.LogicalLocation::new(
              @location.LocationScheme::parse("smithy-shape"),
              ["com.example", "Shape\{i}"],
            ),
          ),
        )
    }

    let mut diag = @diagnostics.Diagnostic::new(
      code~,
      severity=sev,
      title="Title \{i}",
      message="Message \{i}",
      primary=loc,
    )
    if i % 2 == 0 {
      diag = diag.with_note("note \{i}").with_help("help \{i}")
    }
    if i % 3 == 0 {
      diag = diag.with_suppression(
        @diagnostics.Suppression::new(
          @diagnostics.SuppressionRule::from_code(code),
          reason="law test",
        ),
      )
    }
    if i % 4 == 0 {
      diag = diag.with_data(
        Json::object({ "case": Json::number(i.to_double()) }),
      )
    }

    // Canonical JSON round-trip
    assert_eq(
      @diag_json.diagnostic_from_json(@diag_json.diagnostic_to_json(diag)),
      diag,
    )
    // Canonical JSONL round-trip
    let line = @diag_json.diagnostic_to_jsonl_line(diag)
    assert_eq(@diag_json.diagnostics_from_jsonl(line), [diag])
    // Lossless MEP LSP round-trip
    let lsp = @diag_json.to_lsp_json(diag, sources)
    assert_eq(@diag_json.from_lsp_json(lsp), diag)
  }
}
