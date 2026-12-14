# moonrockz/moon-lander-diagnostics/render

Pure, I/O-free diagnostic renderers producing compact one-line reports, multi-file
codespan terminal reports with Unicode display-width alignment, and structured
styled blocks.

```mbt check
///|
test "render short, codespan, and styled blocks without I/O" {
  let id = @span.SourceId::parse("demo.mbt")
  let sources = @span.SourceMap::empty().with_text(id, "let x = 界 + 1\n")
  let span = @span.Utf16Span::new(
    @span.Utf16Offset::parse(8),
    @span.Utf16Offset::parse(9),
  )
  let diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("GL-PARSE-001"),
      severity=@diagnostics.Error,
      message="unexpected symbol",
    )
    .with_label(
      @diagnostics.Label::primary(
        @location.Source(
          @location.SourceLocation::new(id, span=@location.Utf16(span)),
        ),
        message="not a valid identifier",
      ),
    )
    .with_help("use an ASCII identifier")

  assert_eq(
    @render.render_short(diag, sources),
    "demo.mbt:1:9: error[GL-PARSE-001]: unexpected symbol\n",
  )
  let pretty = @render.render_codespan(diag, sources)
  assert_true(pretty.contains("^^ not a valid identifier"))
  let blocks = @render.to_blocks(diag, sources)
  assert_true(blocks.length() >= 3)
}
```
