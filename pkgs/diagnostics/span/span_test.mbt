///|
test "smart constructors accept valid limits and reject invalid inputs" {
  let id = @span.SourceId::parse("src/main.mbt")
  assert_eq(id.as_str(), "src/main.mbt")
  assert_eq(id.to_string(), "src/main.mbt")

  try @span.SourceId::parse("") catch {
    @span.InvalidCoordinate(rule=@span.EmptySourceId, ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected EmptySourceId")
  }

  try @span.SourceId::parse("a\u0000b") catch {
    @span.InvalidCoordinate(rule=@span.NullInSourceId, ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NullInSourceId")
  }

  assert_eq(@span.ByteOffset::parse(0).value(), 0)
  assert_eq(@span.ByteOffset::zero().value(), 0)
  try @span.ByteOffset::parse(-1) catch {
    @span.InvalidCoordinate(rule=@span.NegativeOffset(-1), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeOffset")
  }

  assert_eq(@span.Utf16Offset::parse(0).value(), 0)
  try @span.Utf16Offset::parse(-1) catch {
    @span.InvalidCoordinate(rule=@span.NegativeOffset(-1), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeOffset")
  }

  assert_eq(@span.ByteLength::parse(0).value(), 0)
  try @span.ByteLength::parse(-1) catch {
    @span.InvalidCoordinate(rule=@span.NegativeLength(-1), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeLength")
  }

  assert_eq(@span.Line::parse(1).value(), 1)
  assert_eq(@span.Line::first().zero_based(), 0)
  try @span.Line::parse(0) catch {
    @span.InvalidCoordinate(rule=@span.NonPositiveLine(0), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveLine")
  }

  assert_eq(@span.Column::parse(1).value(), 1)
  assert_eq(@span.Column::first().zero_based(), 0)
  try @span.Column::parse(0) catch {
    @span.InvalidCoordinate(rule=@span.NonPositiveColumn(0), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveColumn")
  }

  assert_eq(@span.TabWidth::parse(1).value(), 1)
  assert_eq(@span.TabWidth::default().value(), 4)
  try @span.TabWidth::parse(0) catch {
    @span.InvalidCoordinate(rule=@span.NonPositiveTabWidth(0), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveTabWidth")
  }
}

///|
test "span ordering, containment, overlap, merge, and mismatched range units" {
  let b2 = @span.ByteOffset::parse(2)
  let b5 = @span.ByteOffset::parse(5)
  let b4 = @span.ByteOffset::parse(4)
  let b8 = @span.ByteOffset::parse(8)
  let s1 = @span.ByteSpan::new(b2, b5)
  let s2 = @span.ByteSpan::new(b4, b8)
  assert_eq(s1.length().value(), 3)
  assert_true(s1.contains(b2))
  assert_true(!s1.contains(b5))
  assert_true(s1.overlaps(s2))
  assert_eq(s1.merge(s2), @span.ByteSpan::new(b2, b8))

  try @span.ByteSpan::new(b5, b2) catch {
    @span.InvalidCoordinate(rule=@span.ReversedSpan(start=5, end=2), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected ReversedSpan")
  }

  let u2 = @span.Utf16Offset::parse(2)
  let u5 = @span.Utf16Offset::parse(5)
  try @span.Utf16Span::new(u5, u2) catch {
    @span.InvalidCoordinate(rule=@span.ReversedSpan(start=5, end=2), ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected ReversedSpan")
  }

  let p1 = @span.LineCol::new(
    @span.Line::parse(1),
    @span.Column::parse(3),
    unit=@span.Utf16,
  )
  let p2 = @span.LineCol::new(
    @span.Line::parse(1),
    @span.Column::parse(5),
    unit=@span.Scalar,
  )
  let p0 = @span.LineCol::new(
    @span.Line::parse(1),
    @span.Column::parse(1),
    unit=@span.Utf16,
  )
  try @span.LineColRange::new(p1, p2) catch {
    @span.InvalidCoordinate(
      rule=@span.MismatchedColumnUnit(start=@span.Utf16, end=@span.Scalar),
      ..
    ) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected MismatchedColumnUnit")
  }
  try @span.LineColRange::new(p1, p0) catch {
    @span.InvalidCoordinate(rule=@span.ReversedRange, ..) => ()
    err => fail("unexpected error: \{err.message()}")
  } noraise {
    _ => fail("expected ReversedRange")
  }
}

///|
test "SourceText indexes LF, CRLF, and CR and converts multi-byte and non-BMP scalars" {
  // Line 1: "a界😀e\u0301" (a=1b/1u, 界=3b/1u, 😀=4b/2u, e=1b/1u, \u0301=2b/1u => 11 bytes, 6 utf16, 5 scalars)
  // Separator: "\r\n" (2b/2u)
  // Line 2: "xy" (2b/2u)
  // Separator: "\r" (1b/1u)
  // Line 3: "z\n" (z=1b/1u, \n=1b/1u)
  // Line 4: "" (empty line after trailing LF)
  let src = @span.SourceText::new("a界😀e\u0301\r\nxy\rz\n")
  assert_eq(src.line_count(), 4)
  assert_eq(src.line_text(@span.Line::parse(1)), Some("a界😀e\u0301"))
  assert_eq(src.line_text(@span.Line::parse(2)), Some("xy"))
  assert_eq(src.line_text(@span.Line::parse(3)), Some("z"))
  assert_eq(src.line_text(@span.Line::parse(4)), Some(""))
  assert_eq(src.line_text(@span.Line::parse(5)), None)

  // Offset right after "a界😀" is byte 1+3+4=8, utf16 1+1+2=4, scalar 3 (col 4)
  let b8 = @span.ByteOffset::parse(8)
  let u4 = @span.Utf16Offset::parse(4)
  assert_eq(src.byte_to_utf16(b8), u4)
  assert_eq(src.utf16_to_byte(u4), b8)

  let lc_u16 = src.byte_to_line_col(b8, @span.Utf16)
  let lc_scalar = src.byte_to_line_col(b8, @span.Scalar)
  let lc_byte = src.byte_to_line_col(b8, @span.Utf8Byte)
  assert_eq(lc_u16.line().value(), 1)
  assert_eq(lc_u16.column().value(), 5)
  assert_eq(lc_scalar.column().value(), 4)
  assert_eq(lc_byte.column().value(), 9)
  assert_eq(src.line_col_to_byte(lc_u16), b8)
  assert_eq(src.line_col_to_byte(lc_scalar), b8)
  assert_eq(src.line_col_to_byte(lc_byte), b8)

  // EOF clamping: offset past end clamps cleanly to line 4, col 1
  let eof = @span.ByteOffset::parse(999)
  let eof_lc = src.byte_to_line_col(eof, @span.Utf16)
  assert_eq(eof_lc.line().value(), 4)
  assert_eq(eof_lc.column().value(), 1)

  // Empty source EOF
  let empty = @span.SourceText::new("")
  assert_eq(empty.line_count(), 1)
  let empty_lc = empty.byte_to_line_col(@span.ByteOffset::zero(), @span.Utf16)
  assert_eq(empty_lc.line().value(), 1)
  assert_eq(empty_lc.column().value(), 1)
}

///|
test "Unicode display width handles ASCII, CJK, combining marks, emoji, and tabs" {
  assert_eq(@span.char_display_width('a'), 1)
  assert_eq(@span.char_display_width('界'), 2)
  assert_eq(@span.char_display_width('😀'), 2)
  assert_eq(@span.char_display_width('\u0301'), 0)
  assert_eq(@span.display_width("a界😀e\u0301"), 6)
  // "\ta" with tab width 4 => tab advances to col 4, then 'a' => 5
  assert_eq(@span.display_width("\ta"), 5)
  // "ab\tc" with tab width 4 => "ab" (2) + tab (2 -> 4) + "c" (1) => 5
  assert_eq(@span.display_width("ab\tc"), 5)
  assert_eq(@span.display_width("ab\tc", tab_width=@span.TabWidth::parse(2)), 5)
  // visual_column_of_utf16 after "a界😀" (utf16 index 4) => 1 + 2 + 2 = 5
  assert_eq(@span.visual_column_of_utf16("a界😀e\u0301", 4), 5)
}

///|
test "SourceMap is immutable and implements SourceProvider" {
  let id1 = @span.SourceId::parse("a.mbt")
  let id2 = @span.SourceId::parse("b.mbt")
  let map0 = @span.SourceMap::empty()
  let map1 = map0.with_text(id1, "hello")
  let map2 = map1.with_text(id2, "world")
  assert_eq(map0.length(), 0)
  assert_eq(map1.length(), 1)
  assert_eq(map2.length(), 2)
  assert_eq(map1.get(id2), None)
  let provider : &@span.SourceProvider = map2
  assert_true(provider.get_source(id1) is Some(_))
  assert_true(provider.get_source(id2) is Some(_))
}
