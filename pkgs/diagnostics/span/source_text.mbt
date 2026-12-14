///|
/// Return the number of UTF-8 bytes and UTF-16 code units consumed by the
/// scalar starting at UTF-16 index `i` in `text`.
fn scalar_step(text : String, i : Int32) -> (Int32, Int32) {
  let cu = text.code_unit_at(i).to_int()
  if cu <= 0x7F {
    (1, 1)
  } else if cu <= 0x7FF {
    (2, 1)
  } else if cu >= 0xD800 && cu <= 0xDBFF && i + 1 < text.length() {
    let lo = text.code_unit_at(i + 1).to_int()
    if lo >= 0xDC00 && lo <= 0xDFFF {
      (4, 2)
    } else {
      (3, 1)
    }
  } else {
    (3, 1)
  }
}

///|
/// An immutable, pre-indexed source text buffer supporting fast line lookups
/// and exact UTF-8, UTF-16, and Unicode scalar coordinate conversions.
#derive(Eq, Debug)
pub struct SourceText {
  priv text : String
  priv line_utf16_starts : Array[Int32]
  priv line_utf16_ends : Array[Int32]
  priv line_byte_starts : Array[Int32]
  priv line_byte_ends : Array[Int32]
  priv total_bytes : Int32
  priv total_utf16 : Int32
}

///|
/// Index an immutable source string supporting LF, CRLF, and CR line endings.
pub fn SourceText::new(text : String) -> SourceText {
  let line_utf16_starts : Array[Int32] = [0]
  let line_utf16_ends : Array[Int32] = []
  let line_byte_starts : Array[Int32] = [0]
  let line_byte_ends : Array[Int32] = []
  let len = text.length()
  let mut u : Int32 = 0
  let mut b : Int32 = 0
  while u < len {
    let cu = text.code_unit_at(u).to_int()
    if cu == 0x0A {
      // LF
      line_utf16_ends.push(u)
      line_byte_ends.push(b)
      u = u + 1
      b = b + 1
      line_utf16_starts.push(u)
      line_byte_starts.push(b)
    } else if cu == 0x0D {
      // CR or CRLF
      line_utf16_ends.push(u)
      line_byte_ends.push(b)
      if u + 1 < len && text.code_unit_at(u + 1).to_int() == 0x0A {
        u = u + 2
        b = b + 2
      } else {
        u = u + 1
        b = b + 1
      }
      line_utf16_starts.push(u)
      line_byte_starts.push(b)
    } else {
      let (db, du) = scalar_step(text, u)
      b = b + db
      u = u + du
    }
  }
  line_utf16_ends.push(u)
  line_byte_ends.push(b)
  {
    text,
    line_utf16_starts,
    line_utf16_ends,
    line_byte_starts,
    line_byte_ends,
    total_bytes: b,
    total_utf16: u,
  }
}

///|
/// Return the complete underlying source text.
pub fn SourceText::text(self : SourceText) -> String {
  self.text
}

///|
/// Return the number of lines in this source text (always at least `1`).
pub fn SourceText::line_count(self : SourceText) -> Int32 {
  self.line_utf16_starts.length()
}

///|
/// Return the total UTF-8 byte length of this source text.
pub fn SourceText::byte_len(self : SourceText) -> ByteLength {
  { value: self.total_bytes, }
}

///|
/// Return the total UTF-16 code-unit length of this source text.
pub fn SourceText::utf16_len(self : SourceText) -> Int32 {
  self.total_utf16
}

///|
/// Return the text of a 1-based line without its line terminator, or `None` if out of range.
pub fn SourceText::line_text(self : SourceText, line : Line) -> StringView? {
  let idx = line.zero_based()
  if idx < 0 || idx >= self.line_utf16_starts.length() {
    return None
  }
  let start = self.line_utf16_starts[idx]
  let end = self.line_utf16_ends[idx]
  Some(self.text[start:end])
}

///|
/// Return the byte span of a 1-based line (excluding its line terminator), or `None` if out of range.
pub fn SourceText::line_byte_span(self : SourceText, line : Line) -> ByteSpan? {
  let idx = line.zero_based()
  if idx < 0 || idx >= self.line_byte_starts.length() {
    return None
  }
  Some({
    start: { value: self.line_byte_starts[idx], },
    end: { value: self.line_byte_ends[idx], },
  })
}

///|
/// Return the UTF-16 span of a 1-based line (excluding its line terminator), or `None` if out of range.
pub fn SourceText::line_utf16_span(
  self : SourceText,
  line : Line,
) -> Utf16Span? {
  let idx = line.zero_based()
  if idx < 0 || idx >= self.line_utf16_starts.length() {
    return None
  }
  Some({
    start: { value: self.line_utf16_starts[idx], },
    end: { value: self.line_utf16_ends[idx], },
  })
}

///|
fn find_line_index(starts : Array[Int32], offset : Int32) -> Int32 {
  let mut lo : Int32 = 0
  let mut hi : Int32 = starts.length() - 1
  while lo < hi {
    let mid = lo + (hi - lo + 1) / 2
    if starts[mid] <= offset {
      lo = mid
    } else {
      hi = mid - 1
    }
  }
  lo
}

///|
/// Convert a UTF-8 byte offset to a UTF-16 code-unit offset, clamping EOF and
/// snapping mid-scalar offsets to the enclosing scalar start.
pub fn SourceText::byte_to_utf16(
  self : SourceText,
  offset : ByteOffset,
) -> Utf16Offset {
  let target = if offset.value >= self.total_bytes {
    return { value: self.total_utf16, }
  } else {
    offset.value
  }
  let line_idx = find_line_index(self.line_byte_starts, target)
  let mut b = self.line_byte_starts[line_idx]
  let mut u = self.line_utf16_starts[line_idx]
  while b < target && u < self.total_utf16 {
    let (db, du) = scalar_step(self.text, u)
    if b + db > target {
      break
    }
    b = b + db
    u = u + du
  }
  { value: u, }
}

///|
/// Convert a UTF-16 code-unit offset to a UTF-8 byte offset, clamping EOF and
/// snapping mid-surrogate offsets to the enclosing scalar start.
pub fn SourceText::utf16_to_byte(
  self : SourceText,
  offset : Utf16Offset,
) -> ByteOffset {
  let target = if offset.value >= self.total_utf16 {
    return { value: self.total_bytes, }
  } else {
    offset.value
  }
  let line_idx = find_line_index(self.line_utf16_starts, target)
  let mut b = self.line_byte_starts[line_idx]
  let mut u = self.line_utf16_starts[line_idx]
  while u < target && u < self.total_utf16 {
    let (db, du) = scalar_step(self.text, u)
    if u + du > target {
      break
    }
    b = b + db
    u = u + du
  }
  { value: b, }
}

///|
/// Convert a UTF-8 byte offset to a 1-based `(Line, Column)` in the requested `ColumnUnit`.
pub fn SourceText::byte_to_line_col(
  self : SourceText,
  offset : ByteOffset,
  unit : ColumnUnit,
) -> LineCol {
  let target = if offset.value > self.total_bytes {
    self.total_bytes
  } else {
    offset.value
  }
  let line_idx = find_line_index(self.line_byte_starts, target)
  let line : Line = { value: line_idx + 1, }
  let line_b_start = self.line_byte_starts[line_idx]
  let line_b_end = self.line_byte_ends[line_idx]
  let clamped_target = if target > line_b_end { line_b_end } else { target }
  match unit {
    Utf8Byte => {
      let mut b = line_b_start
      let mut u = self.line_utf16_starts[line_idx]
      while b < clamped_target && u < self.line_utf16_ends[line_idx] {
        let (db, du) = scalar_step(self.text, u)
        if b + db > clamped_target {
          break
        }
        b = b + db
        u = u + du
      }
      { line, column: { value: b - line_b_start + 1, }, unit, }
    }
    Utf16 => {
      let mut b = line_b_start
      let mut u = self.line_utf16_starts[line_idx]
      let u_start = u
      while b < clamped_target && u < self.line_utf16_ends[line_idx] {
        let (db, du) = scalar_step(self.text, u)
        if b + db > clamped_target {
          break
        }
        b = b + db
        u = u + du
      }
      { line, column: { value: u - u_start + 1, }, unit, }
    }
    Scalar => {
      let mut b = line_b_start
      let mut u = self.line_utf16_starts[line_idx]
      let mut scalars : Int32 = 0
      while b < clamped_target && u < self.line_utf16_ends[line_idx] {
        let (db, du) = scalar_step(self.text, u)
        if b + db > clamped_target {
          break
        }
        b = b + db
        u = u + du
        scalars = scalars + 1
      }
      { line, column: { value: scalars + 1, }, unit, }
    }
  }
}

///|
/// Convert a UTF-16 code-unit offset to a 1-based `(Line, Column)` in the requested `ColumnUnit`.
pub fn SourceText::utf16_to_line_col(
  self : SourceText,
  offset : Utf16Offset,
  unit : ColumnUnit,
) -> LineCol {
  let target = if offset.value > self.total_utf16 {
    self.total_utf16
  } else {
    offset.value
  }
  let line_idx = find_line_index(self.line_utf16_starts, target)
  let line : Line = { value: line_idx + 1, }
  let line_u_start = self.line_utf16_starts[line_idx]
  let line_u_end = self.line_utf16_ends[line_idx]
  let clamped_target = if target > line_u_end { line_u_end } else { target }
  match unit {
    Utf16 => {
      let mut u = line_u_start
      while u < clamped_target && u < line_u_end {
        let (_, du) = scalar_step(self.text, u)
        if u + du > clamped_target {
          break
        }
        u = u + du
      }
      { line, column: { value: u - line_u_start + 1, }, unit, }
    }
    Utf8Byte => {
      let mut u = line_u_start
      let mut bytes : Int32 = 0
      while u < clamped_target && u < line_u_end {
        let (db, du) = scalar_step(self.text, u)
        if u + du > clamped_target {
          break
        }
        u = u + du
        bytes = bytes + db
      }
      { line, column: { value: bytes + 1, }, unit, }
    }
    Scalar => {
      let mut u = line_u_start
      let mut scalars : Int32 = 0
      while u < clamped_target && u < line_u_end {
        let (_, du) = scalar_step(self.text, u)
        if u + du > clamped_target {
          break
        }
        u = u + du
        scalars = scalars + 1
      }
      { line, column: { value: scalars + 1, }, unit, }
    }
  }
}

///|
/// Convert a 1-based `LineCol` to a clamped UTF-16 offset.
pub fn SourceText::line_col_to_utf16(
  self : SourceText,
  pos : LineCol,
) -> Utf16Offset {
  let max_idx = self.line_utf16_starts.length() - 1
  let line_idx = if pos.line.zero_based() > max_idx {
    return { value: self.total_utf16, }
  } else {
    pos.line.zero_based()
  }
  let line_u_start = self.line_utf16_starts[line_idx]
  let line_u_end = self.line_utf16_ends[line_idx]
  let want = pos.column.zero_based()
  match pos.unit {
    Utf16 => {
      let target = line_u_start + want
      let clamped = if target > line_u_end { line_u_end } else { target }
      let mut u = line_u_start
      while u < clamped && u < line_u_end {
        let (_, du) = scalar_step(self.text, u)
        if u + du > clamped {
          break
        }
        u = u + du
      }
      { value: u, }
    }
    Scalar => {
      let mut u = line_u_start
      let mut scalars : Int32 = 0
      while scalars < want && u < line_u_end {
        let (_, du) = scalar_step(self.text, u)
        u = u + du
        scalars = scalars + 1
      }
      { value: u, }
    }
    Utf8Byte => {
      let mut u = line_u_start
      let mut bytes : Int32 = 0
      while bytes < want && u < line_u_end {
        let (db, du) = scalar_step(self.text, u)
        if bytes + db > want {
          break
        }
        bytes = bytes + db
        u = u + du
      }
      { value: u, }
    }
  }
}

///|
/// Convert a 1-based `LineCol` to a clamped UTF-8 byte offset.
pub fn SourceText::line_col_to_byte(
  self : SourceText,
  pos : LineCol,
) -> ByteOffset {
  self.utf16_to_byte(self.line_col_to_utf16(pos))
}

///|
/// Convert a `ByteSpan` to a `Utf16Span`, clamping at EOF.
pub fn SourceText::byte_span_to_utf16(
  self : SourceText,
  span : ByteSpan,
) -> Utf16Span {
  let start = self.byte_to_utf16(span.start)
  let end = self.byte_to_utf16(span.end)
  if end.value < start.value {
    { start, end: start, }
  } else {
    { start, end, }
  }
}

///|
/// Convert a `Utf16Span` to a `ByteSpan`, clamping at EOF.
pub fn SourceText::utf16_span_to_byte(
  self : SourceText,
  span : Utf16Span,
) -> ByteSpan {
  let start = self.utf16_to_byte(span.start)
  let end = self.utf16_to_byte(span.end)
  if end.value < start.value {
    { start, end: start, }
  } else {
    { start, end, }
  }
}

///|
/// Convert a `ByteSpan` to a 1-based `LineColRange` in the requested `ColumnUnit`.
pub fn SourceText::byte_span_to_line_col_range(
  self : SourceText,
  span : ByteSpan,
  unit : ColumnUnit,
) -> LineColRange {
  let start = self.byte_to_line_col(span.start, unit)
  let end = self.byte_to_line_col(span.end, unit)
  { start, end, }
}

///|
/// Convert a `Utf16Span` to a 1-based `LineColRange` in the requested `ColumnUnit`.
pub fn SourceText::utf16_span_to_line_col_range(
  self : SourceText,
  span : Utf16Span,
  unit : ColumnUnit,
) -> LineColRange {
  let start = self.utf16_to_line_col(span.start, unit)
  let end = self.utf16_to_line_col(span.end, unit)
  { start, end, }
}

///|
/// Convert a `LineColRange` to a clamped `Utf16Span`.
pub fn SourceText::line_col_range_to_utf16(
  self : SourceText,
  range : LineColRange,
) -> Utf16Span {
  let start = self.line_col_to_utf16(range.start)
  let end = self.line_col_to_utf16(range.end)
  if end.value < start.value {
    { start, end: start, }
  } else {
    { start, end, }
  }
}

///|
/// Convert a `LineColRange` to a clamped `ByteSpan`.
pub fn SourceText::line_col_range_to_byte(
  self : SourceText,
  range : LineColRange,
) -> ByteSpan {
  self.utf16_span_to_byte(self.line_col_range_to_utf16(range))
}
