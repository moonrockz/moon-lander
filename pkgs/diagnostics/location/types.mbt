///|
/// The precision of a source location within a document.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum SpanRef {
  /// A half-open UTF-16 code-unit span.
  Utf16(@span.Utf16Span)
  /// A half-open UTF-8 byte span.
  Bytes(@span.ByteSpan)
  /// A 1-based line-column range with an explicit column unit.
  LineCol(@span.LineColRange)
  /// A single 1-based line without column precision.
  LineOnly(@span.Line)
  /// The entire source document without line or span precision.
  WholeSource
}

///|
/// A location within an identified source document.
#derive(Eq, Compare, Hash, Debug)
pub struct SourceLocation {
  priv source_id : @span.SourceId
  priv origin : @span.SourceOrigin
  priv span : SpanRef
}

///|
/// Construct a source location from valid components.
pub fn SourceLocation::new(
  source_id : @span.SourceId,
  span~ : SpanRef,
  origin~ : @span.SourceOrigin = @span.User,
) -> SourceLocation {
  { source_id, origin, span, }
}

///|
/// Return the source identifier.
pub fn SourceLocation::source_id(self : SourceLocation) -> @span.SourceId {
  self.source_id
}

///|
/// Return the source origin.
pub fn SourceLocation::origin(self : SourceLocation) -> @span.SourceOrigin {
  self.origin
}

///|
/// Return the span reference.
pub fn SourceLocation::span(self : SourceLocation) -> SpanRef {
  self.span
}

///|
/// Resolve this source location to a 1-based `LineColRange` in `unit` when possible.
pub fn SourceLocation::resolve_line_col_range(
  self : SourceLocation,
  provider : &@span.SourceProvider,
  unit : @span.ColumnUnit,
) -> @span.LineColRange? {
  match self.span {
    LineCol(range) =>
      if range.unit() == unit {
        Some(range)
      } else {
        match provider.get_source(self.source_id) {
          Some(src) =>
            Some(
              src.utf16_span_to_line_col_range(
                src.line_col_range_to_utf16(range),
                unit,
              ),
            )
          None => None
        }
      }
    Bytes(span) =>
      match provider.get_source(self.source_id) {
        Some(src) => Some(src.byte_span_to_line_col_range(span, unit))
        None => None
      }
    Utf16(span) =>
      match provider.get_source(self.source_id) {
        Some(src) => Some(src.utf16_span_to_line_col_range(span, unit))
        None => None
      }
    LineOnly(line) => {
      let start = @span.LineCol::new(line, @span.Column::first(), unit~)
      match provider.get_source(self.source_id) {
        Some(src) =>
          match src.line_utf16_span(line) {
            Some(line_span) =>
              Some(src.utf16_span_to_line_col_range(line_span, unit))
            None => Some(@span.LineColRange::point(start))
          }
        None => Some(@span.LineColRange::point(start))
      }
    }
    WholeSource => None
  }
}

///|
/// Format a concise summary such as `file.mbt:12:4` or `file.mbt:12` or `file.mbt`.
pub fn SourceLocation::summary(self : SourceLocation) -> String {
  let id = self.source_id.as_str()
  match self.span {
    LineCol(range) =>
      "\{id}:\{range.start().line().value()}:\{range.start().column().value()}"
    LineOnly(line) => "\{id}:\{line.value()}"
    Bytes(span) => "\{id}@bytes(\{span.start().value()}..\{span.end().value()})"
    Utf16(span) => "\{id}@utf16(\{span.start().value()}..\{span.end().value()})"
    WholeSource => id
  }
}

///|
/// A checked 1-based occurrence number for duplicate fields in a document.
#derive(Eq, Compare, Hash, Debug)
pub struct Occurrence {
  priv value : Int32
}

///|
/// Return the first occurrence (`1`).
pub fn Occurrence::first() -> Occurrence {
  { value: 1, }
}

///|
/// Parse a 1-based occurrence count.
pub fn Occurrence::parse(value : Int32) -> Occurrence raise LocationError {
  if value < 1 {
    raise InvalidLocation(
      input=value.to_string(),
      rule=NonPositiveOccurrence(value),
    )
  }
  { value, }
}

///|
/// Return the 1-based occurrence count.
pub fn Occurrence::value(self : Occurrence) -> Int32 {
  self.value
}

///|
/// A checked 0-based index within a document path.
#derive(Eq, Compare, Hash, Debug)
pub struct PathIndex {
  priv value : Int32
}

///|
/// Return index `0`.
pub fn PathIndex::zero() -> PathIndex {
  { value: 0, }
}

///|
/// Parse a 0-based document path index.
pub fn PathIndex::parse(value : Int32) -> PathIndex raise LocationError {
  if value < 0 {
    raise InvalidLocation(
      input=value.to_string(),
      rule=NegativePathIndex(value),
    )
  }
  { value, }
}

///|
/// Return the 0-based index value.
pub fn PathIndex::value(self : PathIndex) -> Int32 {
  self.value
}

///|
/// One lossless step in a structured document path.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum PathStep {
  /// A named object or record field with optional 1-based duplicate occurrence.
  Field(name~ : String, occurrence~ : Occurrence?)
  /// A 0-based array or list element index.
  Index(PathIndex)
  /// A map entry identified by its string key.
  MapKey(String)
  /// The physical 0-based position of a field value within an object.
  FieldPosition(PathIndex)
  /// The physical 0-based position of a field name within an object.
  FieldNamePosition(PathIndex)
}

///|
/// Escape one RFC 6901 JSON Pointer reference token (`~` -> `~0`, `/` -> `~1`).
pub fn escape_json_pointer_token(token : String) -> String {
  let buf = StringBuilder()
  for ch in token {
    if ch == '~' {
      buf.write_string("~0")
    } else if ch == '/' {
      buf.write_string("~1")
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
/// Unescape one RFC 6901 JSON Pointer reference token, returning `None` on invalid `~` escape.
pub fn unescape_json_pointer_token(token : String) -> String? {
  let buf = StringBuilder()
  let len = token.length()
  let mut i : Int32 = 0
  while i < len {
    let cu = token.code_unit_at(i).to_int()
    if cu == 0x7E {
      // '~'
      if i + 1 >= len {
        return None
      }
      let next = token.code_unit_at(i + 1).to_int()
      if next == 0x30 {
        buf.write_char('~')
      } else if next == 0x31 {
        buf.write_char('/')
      } else {
        return None
      }
      i = i + 2
    } else if cu >= 0xD800 && cu <= 0xDBFF && i + 1 < len {
      let lo = token.code_unit_at(i + 1).to_int()
      if lo >= 0xDC00 && lo <= 0xDFFF {
        let cp = 0x10000 + ((cu - 0xD800) << 10) + (lo - 0xDC00)
        buf.write_char(cp.unsafe_to_char())
        i = i + 2
      } else {
        buf.write_char(cu.unsafe_to_char())
        i = i + 1
      }
    } else {
      buf.write_char(cu.unsafe_to_char())
      i = i + 1
    }
  }
  Some(buf.to_string())
}

///|
/// A structured location inside a JSON, Ion, YAML, or model document.
#derive(Eq, Compare, Hash, Debug)
pub struct DocumentLocation {
  priv source_id : @span.SourceId?
  priv steps : ReadOnlyArray[PathStep]
  priv complete : Bool
  priv span : SpanRef?
}

///|
/// Construct a structured document path location.
pub fn DocumentLocation::new(
  steps : ReadOnlyArray[PathStep],
  source_id? : @span.SourceId,
  complete~ : Bool = true,
  span? : SpanRef,
) -> DocumentLocation {
  { source_id, steps, complete, span, }
}

///|
/// Return the optional backing source identifier.
pub fn DocumentLocation::source_id(self : DocumentLocation) -> @span.SourceId? {
  self.source_id
}

///|
/// Return the immutable sequence of path steps.
pub fn DocumentLocation::steps(
  self : DocumentLocation,
) -> ReadOnlyArray[PathStep] {
  self.steps
}

///|
/// Return whether this path captures the full location without truncation.
pub fn DocumentLocation::complete(self : DocumentLocation) -> Bool {
  self.complete
}

///|
/// Return the optional source span for this document node.
pub fn DocumentLocation::span(self : DocumentLocation) -> SpanRef? {
  self.span
}

///|
/// Project this document location to a deterministic RFC 6901 JSON Pointer string.
pub fn DocumentLocation::to_json_pointer(self : DocumentLocation) -> String {
  let buf = StringBuilder()
  for step in self.steps {
    buf.write_char('/')
    match step {
      Field(name~, ..) => buf.write_string(escape_json_pointer_token(name))
      Index(idx) => buf.write_string(idx.value().to_string())
      MapKey(key) => buf.write_string(escape_json_pointer_token(key))
      FieldPosition(idx) => buf.write_string(idx.value().to_string())
      FieldNamePosition(idx) => buf.write_string(idx.value().to_string())
    }
  }
  buf.to_string()
}

///|
/// Format a concise summary for this document location.
pub fn DocumentLocation::summary(self : DocumentLocation) -> String {
  let pointer = self.to_json_pointer()
  let path_display = if pointer.is_empty() { "/" } else { pointer }
  let suffix = if self.complete { "" } else { " (partial)" }
  match self.source_id {
    Some(id) => "\{id.as_str()}#\{path_display}\{suffix}"
    None => "\{path_display}\{suffix}"
  }
}

///|
/// A checked scheme name identifying a logical address space (for example
/// `morphir-ir`, `smithy-shape`, `krueger-ast`).
#derive(Eq, Compare, Hash, Debug)
pub struct LocationScheme {
  priv text : String
}

///|
fn is_ascii_letter(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

///|
fn is_scheme_char(ch : Char) -> Bool {
  is_ascii_letter(ch) ||
  (ch >= '0' && ch <= '9') ||
  ch == '-' ||
  ch == '_' ||
  ch == '.' ||
  ch == '+'
}

///|
/// Parse a logical location scheme at a boundary.
pub fn LocationScheme::parse(
  text : String,
) -> LocationScheme raise LocationError {
  if text.is_empty() {
    raise InvalidLocation(input=text, rule=EmptyScheme)
  }
  let mut first = true
  for ch in text {
    if first {
      if !is_ascii_letter(ch) {
        raise InvalidLocation(input=text, rule=SchemeMustStartWithLetter(ch))
      }
      first = false
    } else if !is_scheme_char(ch) {
      raise InvalidLocation(input=text, rule=InvalidSchemeCharacter(ch))
    }
  }
  { text, }
}

///|
/// Return the scheme text.
pub fn LocationScheme::as_str(self : LocationScheme) -> String {
  self.text
}

///|
pub impl Show for LocationScheme with fn output(self, logger) {
  logger.write_string(self.text)
}

///|
pub extend LocationScheme with Show::{to_string}

///|
/// A logical IR, AST, or semantic address with optional source backing.
#derive(Eq, Compare, Hash, Debug)
pub struct LogicalLocation {
  priv scheme : LocationScheme
  priv path : ReadOnlyArray[String]
  priv source : SourceLocation?
}

///|
/// Construct a logical location, requiring at least one non-empty path segment.
pub fn LogicalLocation::new(
  scheme : LocationScheme,
  path : ReadOnlyArray[String],
  source? : SourceLocation,
) -> LogicalLocation raise LocationError {
  if path.is_empty() {
    raise InvalidLocation(input=scheme.as_str(), rule=EmptyLogicalPath)
  }
  for seg in path {
    if seg.is_empty() {
      raise InvalidLocation(input=scheme.as_str(), rule=EmptyLogicalSegment)
    }
  }
  { scheme, path, source, }
}

///|
/// Return the logical location scheme.
pub fn LogicalLocation::scheme(self : LogicalLocation) -> LocationScheme {
  self.scheme
}

///|
/// Return the non-empty path segments.
pub fn LogicalLocation::path(self : LogicalLocation) -> ReadOnlyArray[String] {
  self.path
}

///|
/// Return the optional backing source location.
pub fn LogicalLocation::source(self : LogicalLocation) -> SourceLocation? {
  self.source
}

///|
/// Format a concise summary such as `morphir-ir:MyPkg/MyMod/value`.
pub fn LogicalLocation::summary(self : LogicalLocation) -> String {
  let buf = StringBuilder()
  buf.write_string(self.scheme.as_str())
  buf.write_char(':')
  for i, seg in self.path {
    if i > 0 {
      buf.write_char('/')
    }
    buf.write_string(seg)
  }
  buf.to_string()
}

///|
/// A checked 0-based index of an entry in a sequence or protocol transcript.
#derive(Eq, Compare, Hash, Debug)
pub struct EntryIndex {
  priv value : Int32
}

///|
/// Return entry index `0`.
pub fn EntryIndex::zero() -> EntryIndex {
  { value: 0, }
}

///|
/// Parse a 0-based entry index.
pub fn EntryIndex::parse(value : Int32) -> EntryIndex raise LocationError {
  if value < 0 {
    raise InvalidLocation(
      input=value.to_string(),
      rule=NegativeEntryIndex(value),
    )
  }
  { value, }
}

///|
/// Return the 0-based entry index.
pub fn EntryIndex::value(self : EntryIndex) -> Int32 {
  self.value
}

///|
/// A checked non-empty sender or peer identifier in a transcript.
#derive(Eq, Compare, Hash, Debug)
pub struct PeerName {
  priv text : String
}

///|
/// Parse a peer name at a boundary.
pub fn PeerName::parse(text : String) -> PeerName raise LocationError {
  if text.is_empty() {
    raise InvalidLocation(input=text, rule=EmptyPeerName)
  }
  for ch in text {
    let cp = ch.to_int()
    if cp < 0x20 || cp == 0x7F {
      raise InvalidLocation(input=text, rule=ControlCharacterInPeerName(ch))
    }
  }
  { text, }
}

///|
/// Return the peer name text.
pub fn PeerName::as_str(self : PeerName) -> String {
  self.text
}

///|
pub impl Show for PeerName with fn output(self, logger) {
  logger.write_string(self.text)
}

///|
pub extend PeerName with Show::{to_string}

///|
/// A location targeting one entry in a sequence or protocol transcript.
#derive(Eq, Compare, Hash, Debug)
pub struct EntryLocation {
  priv index : EntryIndex
  priv role : PeerName?
  priv source : SourceLocation?
  priv nested : Location?
}

///|
/// Construct a transcript or sequence entry location.
pub fn EntryLocation::new(
  index : EntryIndex,
  role? : PeerName,
  source? : SourceLocation,
  nested? : Location,
) -> EntryLocation {
  { index, role, source, nested, }
}

///|
/// Return the 0-based entry index.
pub fn EntryLocation::index(self : EntryLocation) -> EntryIndex {
  self.index
}

///|
/// Return the optional sender or peer role.
pub fn EntryLocation::role(self : EntryLocation) -> PeerName? {
  self.role
}

///|
/// Return the optional backing source location.
pub fn EntryLocation::source(self : EntryLocation) -> SourceLocation? {
  self.source
}

///|
/// Return the optional nested payload location.
pub fn EntryLocation::nested(self : EntryLocation) -> Location? {
  self.nested
}

///|
/// Format a concise summary for this entry location.
pub fn EntryLocation::summary(self : EntryLocation) -> String {
  let buf = StringBuilder()
  buf.write_string("entry #")
  buf.write_string(self.index.value().to_string())
  if self.role is Some(peer) {
    buf.write_string(" (")
    buf.write_string(peer.as_str())
    buf.write_char(')')
  }
  if self.source is Some(src) {
    buf.write_string(" at ")
    buf.write_string(src.summary())
  }
  if self.nested is Some(inner) {
    buf.write_string(" -> ")
    buf.write_string(inner.summary())
  }
  buf.to_string()
}

///|
/// A lossless diagnostic location covering source spans, document paths,
/// logical addresses, transcript entries, and primary-with-context pairs.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum Location {
  /// A location within an identified source document.
  Source(SourceLocation)
  /// A structured path inside a JSON, Ion, YAML, or model document.
  DocumentPath(DocumentLocation)
  /// A logical IR, AST, or semantic address.
  Logical(LogicalLocation)
  /// An entry inside a sequence or protocol transcript.
  Entry(EntryLocation)
  /// A primary location paired with an enclosing context location.
  Composite(primary~ : Location, context~ : Location)
}

///|
/// Extract the most direct backing `SourceLocation`, if one is present.
pub fn Location::primary_source(self : Location) -> SourceLocation? {
  match self {
    Source(src) => Some(src)
    DocumentPath(doc) =>
      match (doc.source_id, doc.span) {
        (Some(id), Some(span)) => Some(SourceLocation::new(id, span~))
        (Some(id), None) => Some(SourceLocation::new(id, span=WholeSource))
        (None, _) => None
      }
    Logical(logical) => logical.source
    Entry(entry) =>
      match entry.source {
        Some(src) => Some(src)
        None =>
          match entry.nested {
            Some(nested) => nested.primary_source()
            None => None
          }
      }
    Composite(primary~, context~) =>
      match primary.primary_source() {
        Some(src) => Some(src)
        None => context.primary_source()
      }
  }
}

///|
/// Format a concise human-readable summary of this location.
pub fn Location::summary(self : Location) -> String {
  match self {
    Source(src) => src.summary()
    DocumentPath(doc) => doc.summary()
    Logical(logical) => logical.summary()
    Entry(entry) => entry.summary()
    Composite(primary~, context~) =>
      "\{primary.summary()} in \{context.summary()}"
  }
}
