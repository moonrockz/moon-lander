///|
test "RenderConfig enforces context line and max width bounds" {
  let cfg = @render.RenderConfig::default()
  assert_eq(cfg.color(), @render.Never)
  assert_eq(cfg.tab_width().value(), 4)
  assert_eq(cfg.context_lines(), 1)
  assert_eq(cfg.show_suppressed(), false)

  try cfg.with_context_lines(-1) catch {
    @render.InvalidRenderConfig(rule=@render.NegativeContextLines(-1), ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeContextLines")
  }

  try cfg.with_max_width(Some(0)) catch {
    @render.InvalidRenderConfig(rule=@render.NonPositiveMaxWidth(0), ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveMaxWidth")
  }
}

///|
test "render_short formats source and non-source diagnostics and respects show_suppressed" {
  let id = @span.SourceId::parse("app.mbt")
  let map = @span.SourceMap::empty().with_text(id, "let x = 1\n")
  let span = @span.ByteSpan::new(
    @span.ByteOffset::parse(4),
    @span.ByteOffset::parse(5),
  )
  let src_diag = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("GL-PARSE-001"),
    severity=@diagnostics.Error,
    message="unexpected identifier",
    primary=@location.Source(
      @location.SourceLocation::new(id, span=@location.Bytes(span)),
    ),
  )
  let out = @render.render_short(src_diag, map)
  assert_eq(out, "app.mbt:1:5: error[GL-PARSE-001]: unexpected identifier\n")
  assert_true(!out.contains("\u001b"))

  let payload = @location.DocumentLocation::new([
    @location.Field(name="params", occurrence=None),
  ])
  let entry_diag = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("SM-RPC-001"),
    severity=@diagnostics.Danger,
    message="bad param",
    primary=@location.Entry(
      @location.EntryLocation::new(
        @location.EntryIndex::parse(2),
        role=@location.PeerName::parse("server"),
        nested=@location.DocumentPath(payload),
      ),
    ),
  )
  assert_eq(
    @render.render_short(entry_diag, map),
    "entry #2 (server) -> /params: danger[SM-RPC-001]: bad param\n",
  )

  let suppressed = entry_diag.with_suppression(
    @diagnostics.Suppression::new(
      @diagnostics.SuppressionRule::parse("SM-RPC-*"),
    ),
  )
  assert_eq(@render.render_short(suppressed, map), "")
  let shown = @render.render_short(
    suppressed,
    map,
    config=@render.RenderConfig::default().with_show_suppressed(true),
  )
  assert_true(shown.contains("[suppressed]"))
}

///|
test "render_codespan aligns underlines across tabs and wide Unicode text" {
  let id = @span.SourceId::parse("uni.mbt")
  // "\t界e\u0301😀foo"
  // visual cols: '\t' -> 4, '界' -> 2 (col 6), 'e' -> 1 (col 7), '\u0301' -> 0 (col 7), '😀' -> 2 (col 9)
  // utf16 offsets: '\t'=0, '界'=1, 'e'=2, '\u0301'=3, '😀'=4..6, "foo"=6..9
  let line = "\t界e\u0301😀foo"
  let map = @span.SourceMap::empty().with_text(id, line)
  let u_span = @span.Utf16Span::new(
    @span.Utf16Offset::parse(6),
    @span.Utf16Offset::parse(9),
  )
  let diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("KR-PARSE-001"),
      severity=@diagnostics.Error,
      title="Unexpected token",
      message="Found 'foo' after emoji",
    )
    .with_label(
      @diagnostics.Label::primary(
        @location.Source(
          @location.SourceLocation::new(id, span=@location.Utf16(u_span)),
        ),
        message="here",
      ),
    )
    .with_note("tabs expand to 4 columns")
    .with_help("remove 'foo'")
    .with_example("\t界e\u0301😀")
    .with_suggestion(
      @diagnostics.Suggestion::new(
        message="delete token",
        applicability=@diagnostics.MachineApplicable,
        snippet="",
      ),
    )

  let out = @render.render_codespan(diag, map)
  // Expect 9 spaces before "^^^ here" because tab(4) + 界(2) + é(1) + 😀(2) = 9
  assert_true(out.contains("  │          ^^^ here\n"), msg=out)
  assert_true(out.contains("= note: tabs expand to 4 columns"), msg=out)
  assert_true(out.contains("= help: remove 'foo'"), msg=out)
  assert_true(out.contains("= example:"), msg=out)
  assert_true(
    out.contains("= suggestion (machine-applicable): delete token"),
    msg=out,
  )
  assert_true(!out.contains("\u001b"))
}

///|
test "render_codespan handles multi-line lanes, overlapping labels, multi-file, missing source, and per-line ANSI" {
  let id_a = @span.SourceId::parse("a.mbt")
  let id_b = @span.SourceId::parse("b.mbt")
  let id_missing = @span.SourceId::parse("missing.mbt")
  let map = @span.SourceMap::empty()
    .with_text(id_a, "fn main {\n  let x = 1 + 2\n  x\n}\n")
    .with_text(id_b, "let y = 10\n")

  // Multi-line span from line 1 col 9 ("{") to line 4 col 1 ("}")
  let multi = @span.LineColRange::new(
    @span.LineCol::new(
      @span.Line::parse(1),
      @span.Column::parse(9),
      unit=@span.Utf16,
    ),
    @span.LineCol::new(
      @span.Line::parse(4),
      @span.Column::parse(1),
      unit=@span.Utf16,
    ),
  )
  // Two overlapping labels on line 2 ("let x = 1 + 2")
  let overlap1 = @span.LineColRange::new(
    @span.LineCol::new(
      @span.Line::parse(2),
      @span.Column::parse(3),
      unit=@span.Utf16,
    ),
    @span.LineCol::new(
      @span.Line::parse(2),
      @span.Column::parse(14),
      unit=@span.Utf16,
    ),
  )
  let overlap2 = @span.LineColRange::new(
    @span.LineCol::new(
      @span.Line::parse(2),
      @span.Column::parse(11),
      unit=@span.Utf16,
    ),
    @span.LineCol::new(
      @span.Line::parse(2),
      @span.Column::parse(14),
      unit=@span.Utf16,
    ),
  )

  let diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("SM-PARSE-010"),
      severity=@diagnostics.Warning,
      message="complex diagnostic",
    )
    .with_label(
      @diagnostics.Label::primary(
        @location.Source(
          @location.SourceLocation::new(id_a, span=@location.LineCol(multi)),
        ),
        message="block ends here",
      ),
    )
    .with_label(
      @diagnostics.Label::secondary(
        @location.Source(
          @location.SourceLocation::new(id_a, span=@location.LineCol(overlap1)),
        ),
        message="binding",
      ),
    )
    .with_label(
      @diagnostics.Label::secondary(
        @location.Source(
          @location.SourceLocation::new(id_a, span=@location.LineCol(overlap2)),
        ),
        message="rhs",
      ),
    )
    .with_label(
      @diagnostics.Label::secondary(
        @location.Source(
          @location.SourceLocation::new(
            id_b,
            span=@location.LineOnly(@span.Line::parse(1)),
          ),
        ),
        message="second file",
      ),
    )
    .with_label(
      @diagnostics.Label::secondary(
        @location.Source(
          @location.SourceLocation::new(
            id_missing,
            span=@location.LineOnly(@span.Line::parse(7)),
          ),
        ),
        message="unavailable source",
      ),
    )

  let plain = @render.render_codespan(diag, map)
  assert_true(plain.contains("a.mbt:1:9"), msg=plain)
  assert_true(plain.contains("b.mbt:1:1"), msg=plain)
  assert_true(plain.contains("missing.mbt:7: unavailable source"), msg=plain)
  assert_true(plain.contains("╭─"), msg=plain)
  assert_true(plain.contains("╰─"), msg=plain)
  assert_true(plain.contains("binding"), msg=plain)
  assert_true(plain.contains("rhs"), msg=plain)

  // Per-line ANSI painting: every line that opens an ANSI escape must also end/contain reset
  let colored = @render.render_codespan(
    diag,
    map,
    config=@render.RenderConfig::default().with_color(@render.Always),
  )
  assert_true(colored.contains("\u001b["))
  for line in colored.split("\n") {
    let s = line.to_owned()
    if s.contains("\u001b[") {
      assert_true(s.contains("\u001b[0m"), msg="missing reset on line: \{s}")
    }
  }
}

///|
test "to_blocks and render_blocks preserve Elm-style block structure" {
  let id = @span.SourceId::parse("Main.elm")
  let map = @span.SourceMap::empty().with_text(id, "x = 1 + \"a\"\n")
  let diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("KR-TYPE-002"),
      severity=@diagnostics.Error,
      title="TYPE MISMATCH",
      message="Cannot add number and string.",
      primary=@location.Source(
        @location.SourceLocation::new(
          id,
          span=@location.LineOnly(@span.Line::parse(1)),
        ),
      ),
    )
    .with_note("The (+) operator requires two numbers.")
    .with_help("Convert the string or use (++).")
    .with_example("1 + 2")
    .with_suggestion(
      @diagnostics.Suggestion::new(
        message="use string concatenation",
        snippet="\"1\" ++ \"a\"",
      ),
    )

  let blocks = @render.to_blocks(diag, map)
  assert_eq(blocks.length(), 7)
  guard blocks[0] is @render.Heading(_) else { fail("expected Heading") }
  guard blocks[1] is @render.Text(_) else { fail("expected Text") }
  guard blocks[2] is @render.Excerpt(source="Main.elm", ..) else {
    fail("expected Excerpt")
  }
  guard blocks[3] is @render.Note(_) else { fail("expected Note") }
  guard blocks[4] is @render.Help(_) else { fail("expected Help") }
  guard blocks[5] is @render.Example("1 + 2") else { fail("expected Example") }
  guard blocks[6] is @render.Suggestion(..) else { fail("expected Suggestion") }

  let rendered = @render.render_blocks(blocks)
  assert_true(rendered.contains("TYPE MISMATCH"), msg=rendered)
  assert_true(rendered.contains("-- Main.elm --"), msg=rendered)
  assert_true(rendered.contains("help: Convert the string"), msg=rendered)
  assert_true(!rendered.contains("\u001b"))
}

///|
test "ColorMode::Always resets and reopens ANSI styling across embedded newlines" {
  let id = @span.SourceId::parse("multi_msg.mbt")
  let map = @span.SourceMap::empty().with_text(id, "let x = 1\n")
  let diag = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("E-NEWLINE"),
      severity=@diagnostics.Error,
      title="first title line\nsecond title line",
      message="primary message",
    )
    .with_label(
      @diagnostics.Label::primary(
        @location.Source(
          @location.SourceLocation::new(
            id,
            span=@location.LineOnly(@span.Line::parse(1)),
          ),
        ),
        message="label line 1\r\nlabel line 2",
      ),
    )
    .with_note("note line 1\n\nnote line 3")

  let colored = @render.render_codespan(
    diag,
    map,
    config=@render.RenderConfig::default().with_color(@render.Always),
  )
  // Multi-line styled title resets before '\n' and reopens after '\n'
  assert_true(
    colored.contains(
      "\u001b[1m: first title line\u001b[0m\n\u001b[1msecond title line\u001b[0m",
    ),
    msg=colored,
  )
  // Multi-line styled CRLF label resets before "\r\n" and reopens after "\r\n"
  assert_true(
    colored.contains(
      "label line 1\u001b[0m\r\n\u001b[1;31mlabel line 2\u001b[0m",
    ),
    msg=colored,
  )
  for line in colored.split("\n") {
    let s = line.to_owned()
    if s.contains("\u001b[") {
      assert_true(
        s.contains("\u001b[0m"),
        msg="unterminated ANSI on line: \{s}",
      )
    }
  }

  let colored_blocks = @render.render_blocks(
    [
      @render.Note([
        @render.StyledChunk::new(@render.Note, "note line 1\n\nnote line 3"),
      ]),
    ],
    color=@render.Always,
  )
  // Empty middle line inside a styled block does not emit dangling ANSI sequences
  assert_true(
    colored_blocks.contains(
      "\u001b[1;36mnote line 1\u001b[0m\n\n\u001b[1;36mnote line 3\u001b[0m",
    ),
    msg=colored_blocks,
  )
  for line in colored_blocks.split("\n") {
    let s = line.to_owned()
    if s.contains("\u001b[") {
      assert_true(
        s.contains("\u001b[0m"),
        msg="unterminated ANSI in blocks on line: \{s}",
      )
    }
  }
}
