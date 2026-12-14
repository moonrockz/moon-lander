# moonrockz/moon-lander-diagnostics/json

Versioned lossless canonical JSON and JSONL codecs, bidirectional LSP 3.17 / MEP
conversion, and SARIF 2.1.0 emission over `moonbitlang/core/json`.

```mbt check
///|
test "emit canonical JSONL, LSP 3.17 / MEP, and SARIF 2.1.0" {
  let sid = @span.SourceId::parse("model.smithy")
  let sources = @span.SourceMap::empty().with_text(sid, "structure Foo {}\n")
  let span = @span.Utf16Span::new(
    @span.Utf16Offset::parse(10),
    @span.Utf16Offset::parse(13),
  )
  let code = @diagnostics.Code::parse("SM-MODEL.Empty")
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code~,
      default_severity=@diagnostics.Warning,
      title="Empty structure",
    ),
  )
  let diag = @diagnostics.Diagnostic::new(
    code~,
    severity=@diagnostics.Warning,
    message="Structure 'Foo' has no members",
    primary=@location.Source(
      @location.SourceLocation::new(sid, span=@location.Utf16(span)),
    ),
  )
  let bag = @diagnostics.DiagnosticBag::from_array([diag])

  // Canonical JSONL round-trip
  let line = @diag_json.bag_to_jsonl(bag)
  assert_eq(@diag_json.diagnostics_from_jsonl(line), [diag])

  // LSP 3.17 / MEP round-trip
  let lsp = @diag_json.to_lsp_json(diag, sources, registry=reg)
  assert_eq(@diag_json.from_lsp_json(lsp), diag)

  // SARIF 2.1.0 emission
  let tool = @diag_json.ToolInfo::new(name="smithy")
  let sarif = @diag_json.to_sarif_json(tool, bag, sources, registry=reg)
  guard sarif is { "version": "2.1.0", "runs": Array(runs), .. } else {
    fail("expected SARIF 2.1.0")
  }
  assert_eq(runs.length(), 1)
}
```
