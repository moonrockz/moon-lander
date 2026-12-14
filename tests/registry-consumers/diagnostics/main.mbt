///|
fn main raise {
  let id = @span.SourceId::parse("sample.mbt")
  let sources = @span.SourceMap::empty().with_text(id, "a界😀\nnext\n")
  let span = @span.ByteSpan::new(
    @span.ByteOffset::parse(4),
    @span.ByteOffset::parse(8),
  )
  let code = @library.Code::parse("SM-SCAN-001")
  let diag = @library.Diagnostic::new(
    code~,
    severity=@library.Danger,
    message="unexpected emoji",
    primary=@location.Source(
      @location.SourceLocation::new(id, span=@location.Bytes(span)),
    ),
  )
  let bag = @library.DiagnosticBag::from_array([diag])
  let rendered = @render.render_codespan(diag, sources)
  assert_true(rendered.contains("SM-SCAN-001"))
  let jsonl = @diag_json.bag_to_jsonl(bag)
  assert_eq(@diag_json.diagnostics_from_jsonl(jsonl), [diag])
  let lsp = @diag_json.to_lsp_json(diag, sources)
  assert_eq(@diag_json.from_lsp_json(lsp), diag)
  let sarif = @diag_json.to_sarif_json(
    @diag_json.ToolInfo::new(name="registry-consumer"),
    bag,
    sources,
  )
  guard sarif is { "version": "2.1.0", .. } else {
    fail("expected SARIF 2.1.0")
  }
  println("ok")
}
