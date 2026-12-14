# moonrockz/moon-lander-diagnostics/span

Checked unit-tagged source coordinates, `SourceText` line indexing and conversions,
pure `SourceProvider` lookup, and Unicode display-width calculation.

```mbt check
///|
test "convert non-BMP offsets and compute visual width" {
  let source = @span.SourceText::new("a界😀b\nnext")
  let byte_offset = @span.ByteOffset::parse(8)
  let utf16_lc = source.byte_to_line_col(byte_offset, @span.Utf16)
  let scalar_lc = source.byte_to_line_col(byte_offset, @span.Scalar)
  assert_eq(utf16_lc.line().value(), 1)
  assert_eq(utf16_lc.column().value(), 5)
  assert_eq(scalar_lc.column().value(), 4)
  assert_eq(@span.display_width("a界😀b"), 6)
}
```
