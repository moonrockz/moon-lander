///|
/// The unit used to count columns on a source line.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum ColumnUnit {
  /// UTF-16 code units (LSP, Smithy, JavaScript, MoonBit String indexing).
  Utf16
  /// Unicode scalar values (Krueger, Rust `char` count).
  Scalar
  /// UTF-8 encoded byte count.
  Utf8Byte
}

///|
pub impl Show for ColumnUnit with fn output(self, logger) {
  logger.write_string(
    match self {
      Utf16 => "utf16"
      Scalar => "scalar"
      Utf8Byte => "utf8-byte"
    },
  )
}

///|
/// The origin of a source document.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum SourceOrigin {
  /// User-authored source text.
  User
  /// Built-in or prelude source supplied by a tool.
  BuiltIn
  /// Generated source produced by a compiler or code generator.
  Generated
  /// Synthetic or virtual source that has no file on disk.
  Synthetic
}

///|
pub impl Show for SourceOrigin with fn output(self, logger) {
  logger.write_string(
    match self {
      User => "user"
      BuiltIn => "built-in"
      Generated => "generated"
      Synthetic => "synthetic"
    },
  )
}

///|
/// The rule that a coordinate or span input broke.
#derive(Eq, Debug)
pub enum CoordinateRule {
  /// The source identifier is empty.
  EmptySourceId
  /// The source identifier contains a NUL character.
  NullInSourceId
  /// A 0-based offset is below `0`.
  NegativeOffset(Int32)
  /// A byte length is below `0`.
  NegativeLength(Int32)
  /// A 1-based line number is below `1`.
  NonPositiveLine(Int32)
  /// A 1-based column number is below `1`.
  NonPositiveColumn(Int32)
  /// A tab width is below `1`.
  NonPositiveTabWidth(Int32)
  /// The end offset of a span precedes its start offset.
  ReversedSpan(start~ : Int32, end~ : Int32)
  /// The start and end of a line-column range declare different column units.
  MismatchedColumnUnit(start~ : ColumnUnit, end~ : ColumnUnit)
  /// The end position of a line-column range precedes its start position.
  ReversedRange
}

///|
/// A coordinate or span construction failure.
#derive(Eq, Debug)
pub suberror CoordinateError {
  /// The input broke the named coordinate rule.
  InvalidCoordinate(input~ : String, rule~ : CoordinateRule)
}

///|
/// Describe the broken coordinate rule for people.
pub fn CoordinateError::message(self : CoordinateError) -> String {
  let InvalidCoordinate(input~, rule~) = self
  let reason = match rule {
    EmptySourceId => "source id must not be empty"
    NullInSourceId => "source id must not contain a NUL character"
    NegativeOffset(n) => "offset \{n} must be at least 0"
    NegativeLength(n) => "byte length \{n} must be at least 0"
    NonPositiveLine(n) => "line number \{n} must be at least 1"
    NonPositiveColumn(n) => "column number \{n} must be at least 1"
    NonPositiveTabWidth(n) => "tab width \{n} must be at least 1"
    ReversedSpan(start~, end~) =>
      "span end \{end} must be greater than or equal to start \{start}"
    MismatchedColumnUnit(start~, end~) =>
      "range start unit \{start} does not match end unit \{end}"
    ReversedRange => "line-column range end must not precede start"
  }
  "Invalid coordinate \{input.escape()}: \{reason}"
}

///|
/// A checked, non-empty identifier for a source file, URI, or virtual document.
#derive(Eq, Compare, Hash, Debug)
pub struct SourceId {
  priv text : String
}

///|
/// Parse a source identifier at a boundary.
pub fn SourceId::parse(text : String) -> SourceId raise CoordinateError {
  if text.is_empty() {
    raise InvalidCoordinate(input=text, rule=EmptySourceId)
  }
  for i in 0..<text.length() {
    if text.code_unit_at(i) == 0 {
      raise InvalidCoordinate(input=text, rule=NullInSourceId)
    }
  }
  { text, }
}

///|
/// Return the underlying source identifier string.
pub fn SourceId::as_str(self : SourceId) -> String {
  self.text
}

///|
pub impl Show for SourceId with fn output(self, logger) {
  logger.write_string(self.text)
}

///|
pub extend SourceId with Show::{to_string}

///|
/// A checked 0-based UTF-8 byte offset.
#derive(Eq, Compare, Hash, Debug)
pub struct ByteOffset {
  priv value : Int32
}

///|
/// Return byte offset `0`.
pub fn ByteOffset::zero() -> ByteOffset {
  { value: 0, }
}

///|
/// Parse a 0-based UTF-8 byte offset.
pub fn ByteOffset::parse(value : Int32) -> ByteOffset raise CoordinateError {
  if value < 0 {
    raise InvalidCoordinate(input=value.to_string(), rule=NegativeOffset(value))
  }
  { value, }
}

///|
/// Return the raw 0-based byte offset.
pub fn ByteOffset::value(self : ByteOffset) -> Int32 {
  self.value
}

///|
/// Advance this byte offset by a non-negative byte length.
pub fn ByteOffset::advance(self : ByteOffset, len : ByteLength) -> ByteOffset {
  { value: self.value + len.value, }
}

///|
/// A checked 0-based UTF-16 code-unit offset.
#derive(Eq, Compare, Hash, Debug)
pub struct Utf16Offset {
  priv value : Int32
}

///|
/// Return UTF-16 offset `0`.
pub fn Utf16Offset::zero() -> Utf16Offset {
  { value: 0, }
}

///|
/// Parse a 0-based UTF-16 code-unit offset.
pub fn Utf16Offset::parse(value : Int32) -> Utf16Offset raise CoordinateError {
  if value < 0 {
    raise InvalidCoordinate(input=value.to_string(), rule=NegativeOffset(value))
  }
  { value, }
}

///|
/// Return the raw 0-based UTF-16 code-unit offset.
pub fn Utf16Offset::value(self : Utf16Offset) -> Int32 {
  self.value
}

///|
/// A checked non-negative UTF-8 byte length.
#derive(Eq, Compare, Hash, Debug)
pub struct ByteLength {
  priv value : Int32
}

///|
/// Return byte length `0`.
pub fn ByteLength::zero() -> ByteLength {
  { value: 0, }
}

///|
/// Parse a non-negative UTF-8 byte length.
pub fn ByteLength::parse(value : Int32) -> ByteLength raise CoordinateError {
  if value < 0 {
    raise InvalidCoordinate(input=value.to_string(), rule=NegativeLength(value))
  }
  { value, }
}

///|
/// Return the raw byte length.
pub fn ByteLength::value(self : ByteLength) -> Int32 {
  self.value
}

///|
/// A checked 1-based line number.
#derive(Eq, Compare, Hash, Debug)
pub struct Line {
  priv value : Int32
}

///|
/// Return the first line (`1`).
pub fn Line::first() -> Line {
  { value: 1, }
}

///|
/// Parse a 1-based line number.
pub fn Line::parse(value : Int32) -> Line raise CoordinateError {
  if value < 1 {
    raise InvalidCoordinate(
      input=value.to_string(),
      rule=NonPositiveLine(value),
    )
  }
  { value, }
}

///|
/// Return the 1-based line number.
pub fn Line::value(self : Line) -> Int32 {
  self.value
}

///|
/// Return the 0-based line index (for LSP and array indexing).
pub fn Line::zero_based(self : Line) -> Int32 {
  self.value - 1
}

///|
/// A checked 1-based column number.
#derive(Eq, Compare, Hash, Debug)
pub struct Column {
  priv value : Int32
}

///|
/// Return the first column (`1`).
pub fn Column::first() -> Column {
  { value: 1, }
}

///|
/// Parse a 1-based column number.
pub fn Column::parse(value : Int32) -> Column raise CoordinateError {
  if value < 1 {
    raise InvalidCoordinate(
      input=value.to_string(),
      rule=NonPositiveColumn(value),
    )
  }
  { value, }
}

///|
/// Return the 1-based column number.
pub fn Column::value(self : Column) -> Int32 {
  self.value
}

///|
/// Return the 0-based column index.
pub fn Column::zero_based(self : Column) -> Int32 {
  self.value - 1
}

///|
/// A checked positive tab-stop width.
#derive(Eq, Compare, Hash, Debug)
pub struct TabWidth {
  priv value : Int32
}

///|
/// Return the default 4-space tab width.
pub fn TabWidth::default() -> TabWidth {
  { value: 4, }
}

///|
/// Parse a positive tab width.
pub fn TabWidth::parse(value : Int32) -> TabWidth raise CoordinateError {
  if value < 1 {
    raise InvalidCoordinate(
      input=value.to_string(),
      rule=NonPositiveTabWidth(value),
    )
  }
  { value, }
}

///|
/// Return the raw positive tab width.
pub fn TabWidth::value(self : TabWidth) -> Int32 {
  self.value
}

///|
/// A 1-based line and column paired with its explicit column unit.
#derive(Eq, Compare, Hash, Debug)
pub struct LineCol {
  priv line : Line
  priv column : Column
  priv unit : ColumnUnit
}

///|
/// Construct a line-column coordinate from valid parts.
pub fn LineCol::new(
  line : Line,
  column : Column,
  unit~ : ColumnUnit,
) -> LineCol {
  { line, column, unit, }
}

///|
/// Return the 1-based line number.
pub fn LineCol::line(self : LineCol) -> Line {
  self.line
}

///|
/// Return the 1-based column number.
pub fn LineCol::column(self : LineCol) -> Column {
  self.column
}

///|
/// Return the column unit.
pub fn LineCol::unit(self : LineCol) -> ColumnUnit {
  self.unit
}

///|
/// A checked ordered half-open UTF-8 byte span `[start, end)`.
#derive(Eq, Compare, Hash, Debug)
pub struct ByteSpan {
  priv start : ByteOffset
  priv end : ByteOffset
}

///|
/// Construct an ordered byte span, failing if `end < start`.
pub fn ByteSpan::new(
  start : ByteOffset,
  end : ByteOffset,
) -> ByteSpan raise CoordinateError {
  if end.value < start.value {
    raise InvalidCoordinate(
      input="\{start.value}..\{end.value}",
      rule=ReversedSpan(start=start.value, end=end.value),
    )
  }
  { start, end, }
}

///|
/// Construct a zero-width byte span at a single offset.
pub fn ByteSpan::point(offset : ByteOffset) -> ByteSpan {
  { start: offset, end: offset, }
}

///|
/// Construct a byte span from a start offset and non-negative length.
pub fn ByteSpan::from_offset_and_length(
  start : ByteOffset,
  length : ByteLength,
) -> ByteSpan {
  { start, end: start.advance(length), }
}

///|
/// Return the inclusive start byte offset.
pub fn ByteSpan::start(self : ByteSpan) -> ByteOffset {
  self.start
}

///|
/// Return the exclusive end byte offset.
pub fn ByteSpan::end(self : ByteSpan) -> ByteOffset {
  self.end
}

///|
/// Return the byte length of this span.
pub fn ByteSpan::length(self : ByteSpan) -> ByteLength {
  { value: self.end.value - self.start.value, }
}

///|
/// Return true when this span has zero width.
pub fn ByteSpan::is_empty(self : ByteSpan) -> Bool {
  self.start.value == self.end.value
}

///|
/// Return true when `offset` lies within `[start, end)` or equals `start` for an empty span.
pub fn ByteSpan::contains(self : ByteSpan, offset : ByteOffset) -> Bool {
  if self.is_empty() {
    offset.value == self.start.value
  } else {
    offset.value >= self.start.value && offset.value < self.end.value
  }
}

///|
/// Return true when two byte spans overlap (or touch at the same point when empty).
pub fn ByteSpan::overlaps(self : ByteSpan, other : ByteSpan) -> Bool {
  if self.is_empty() && other.is_empty() {
    self.start.value == other.start.value
  } else if self.is_empty() {
    other.contains(self.start)
  } else if other.is_empty() {
    self.contains(other.start)
  } else {
    self.start.value < other.end.value && other.start.value < self.end.value
  }
}

///|
/// Return the smallest byte span enclosing both spans.
pub fn ByteSpan::merge(self : ByteSpan, other : ByteSpan) -> ByteSpan {
  let start = if self.start.value <= other.start.value {
    self.start
  } else {
    other.start
  }
  let end = if self.end.value >= other.end.value { self.end } else { other.end }
  { start, end, }
}

///|
/// A checked ordered half-open UTF-16 code-unit span `[start, end)`.
#derive(Eq, Compare, Hash, Debug)
pub struct Utf16Span {
  priv start : Utf16Offset
  priv end : Utf16Offset
}

///|
/// Construct an ordered UTF-16 span, failing if `end < start`.
pub fn Utf16Span::new(
  start : Utf16Offset,
  end : Utf16Offset,
) -> Utf16Span raise CoordinateError {
  if end.value < start.value {
    raise InvalidCoordinate(
      input="\{start.value}..\{end.value}",
      rule=ReversedSpan(start=start.value, end=end.value),
    )
  }
  { start, end, }
}

///|
/// Construct a zero-width UTF-16 span at a single offset.
pub fn Utf16Span::point(offset : Utf16Offset) -> Utf16Span {
  { start: offset, end: offset, }
}

///|
/// Return the inclusive start UTF-16 offset.
pub fn Utf16Span::start(self : Utf16Span) -> Utf16Offset {
  self.start
}

///|
/// Return the exclusive end UTF-16 offset.
pub fn Utf16Span::end(self : Utf16Span) -> Utf16Offset {
  self.end
}

///|
/// Return the number of UTF-16 code units in this span.
pub fn Utf16Span::length(self : Utf16Span) -> Int32 {
  self.end.value - self.start.value
}

///|
/// Return true when this span has zero width.
pub fn Utf16Span::is_empty(self : Utf16Span) -> Bool {
  self.start.value == self.end.value
}

///|
/// Return true when `offset` lies within `[start, end)` or equals `start` for an empty span.
pub fn Utf16Span::contains(self : Utf16Span, offset : Utf16Offset) -> Bool {
  if self.is_empty() {
    offset.value == self.start.value
  } else {
    offset.value >= self.start.value && offset.value < self.end.value
  }
}

///|
/// Return true when two UTF-16 spans overlap.
pub fn Utf16Span::overlaps(self : Utf16Span, other : Utf16Span) -> Bool {
  if self.is_empty() && other.is_empty() {
    self.start.value == other.start.value
  } else if self.is_empty() {
    other.contains(self.start)
  } else if other.is_empty() {
    self.contains(other.start)
  } else {
    self.start.value < other.end.value && other.start.value < self.end.value
  }
}

///|
/// Return the smallest UTF-16 span enclosing both spans.
pub fn Utf16Span::merge(self : Utf16Span, other : Utf16Span) -> Utf16Span {
  let start = if self.start.value <= other.start.value {
    self.start
  } else {
    other.start
  }
  let end = if self.end.value >= other.end.value { self.end } else { other.end }
  { start, end, }
}

///|
/// A checked ordered 1-based line-column range with a single column unit.
#derive(Eq, Compare, Hash, Debug)
pub struct LineColRange {
  priv start : LineCol
  priv end : LineCol
}

///|
/// Construct an ordered line-column range, failing if units differ or `end < start`.
pub fn LineColRange::new(
  start : LineCol,
  end : LineCol,
) -> LineColRange raise CoordinateError {
  if start.unit != end.unit {
    raise InvalidCoordinate(
      input="\{start.line.value}:\{start.column.value}..\{end.line.value}:\{end.column.value}",
      rule=MismatchedColumnUnit(start=start.unit, end=end.unit),
    )
  }
  if end.line.value < start.line.value ||
    (
      end.line.value == start.line.value &&
      end.column.value < start.column.value
    ) {
    raise InvalidCoordinate(
      input="\{start.line.value}:\{start.column.value}..\{end.line.value}:\{end.column.value}",
      rule=ReversedRange,
    )
  }
  { start, end, }
}

///|
/// Construct a zero-width range at a single line-column coordinate.
pub fn LineColRange::point(position : LineCol) -> LineColRange {
  { start: position, end: position, }
}

///|
/// Return the start position.
pub fn LineColRange::start(self : LineColRange) -> LineCol {
  self.start
}

///|
/// Return the end position.
pub fn LineColRange::end(self : LineColRange) -> LineCol {
  self.end
}

///|
/// Return the shared column unit of this range.
pub fn LineColRange::unit(self : LineColRange) -> ColumnUnit {
  self.start.unit
}

///|
/// Return true when start and end are identical.
pub fn LineColRange::is_empty(self : LineColRange) -> Bool {
  self.start == self.end
}

///|
/// Return true when start and end lie on the same line.
pub fn LineColRange::is_single_line(self : LineColRange) -> Bool {
  self.start.line == self.end.line
}
