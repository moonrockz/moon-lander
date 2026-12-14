///|
/// Sorted inclusive Unicode code point ranges that occupy zero terminal columns
/// (Unicode 16.0 combining marks, format characters, variation selectors, and
/// Hangul Jamo medial/final vowels).
let zero_width_ranges : ReadOnlyArray[(Int32, Int32)] = [
  (0x0000, 0x001F),
  (0x007F, 0x009F),
  (0x00AD, 0x00AD),
  (0x0300, 0x036F),
  (0x0483, 0x0489),
  (0x0591, 0x05BD),
  (0x05BF, 0x05BF),
  (0x05C1, 0x05C2),
  (0x05C4, 0x05C5),
  (0x05C7, 0x05C7),
  (0x0610, 0x061A),
  (0x061C, 0x061C),
  (0x064B, 0x065F),
  (0x0670, 0x0670),
  (0x06D6, 0x06DC),
  (0x06DF, 0x06E4),
  (0x06E7, 0x06E8),
  (0x06EA, 0x06ED),
  (0x0711, 0x0711),
  (0x0730, 0x074A),
  (0x07A6, 0x07B0),
  (0x0901, 0x0902),
  (0x093C, 0x093C),
  (0x0941, 0x0948),
  (0x094D, 0x094D),
  (0x0951, 0x0957),
  (0x0962, 0x0963),
  (0x0E31, 0x0E31),
  (0x0E34, 0x0E3A),
  (0x0E47, 0x0E4E),
  (0x1160, 0x11FF),
  (0x1AB0, 0x1AFF),
  (0x1DC0, 0x1DFF),
  (0x200B, 0x200F),
  (0x202A, 0x202E),
  (0x2060, 0x206F),
  (0x20D0, 0x20FF),
  (0xFE00, 0xFE0F),
  (0xFE20, 0xFE2F),
  (0xFEFF, 0xFEFF),
  (0xE0100, 0xE01EF),
]

///|
/// Sorted inclusive Unicode code point ranges that occupy two terminal columns
/// (Unicode 16.0 East Asian Wide, Fullwidth, CJK, Hangul, and wide emoji blocks).
let wide_ranges : ReadOnlyArray[(Int32, Int32)] = [
  (0x1100, 0x115F),
  (0x231A, 0x231B),
  (0x2329, 0x232A),
  (0x23E9, 0x23EC),
  (0x23F0, 0x23F0),
  (0x23F3, 0x23F3),
  (0x25FD, 0x25FE),
  (0x2614, 0x2615),
  (0x2648, 0x2653),
  (0x267F, 0x267F),
  (0x2693, 0x2693),
  (0x26A1, 0x26A1),
  (0x26AA, 0x26AB),
  (0x26BD, 0x26BE),
  (0x26C4, 0x26C5),
  (0x26CE, 0x26CE),
  (0x26D4, 0x26D4),
  (0x26EA, 0x26EA),
  (0x26F2, 0x26F3),
  (0x26F5, 0x26F5),
  (0x26FA, 0x26FA),
  (0x26FD, 0x26FD),
  (0x2705, 0x2705),
  (0x270A, 0x270B),
  (0x2728, 0x2728),
  (0x274C, 0x274C),
  (0x274E, 0x274E),
  (0x2753, 0x2755),
  (0x2757, 0x2757),
  (0x2795, 0x2797),
  (0x27B0, 0x27B0),
  (0x27BF, 0x27BF),
  (0x2B1B, 0x2B1C),
  (0x2B50, 0x2B50),
  (0x2B55, 0x2B55),
  (0x2E80, 0x303E),
  (0x3040, 0x3247),
  (0x3250, 0x4DBF),
  (0x4E00, 0xA4CF),
  (0xA960, 0xA97F),
  (0xAC00, 0xD7A3),
  (0xF900, 0xFAFF),
  (0xFE10, 0xFE19),
  (0xFE30, 0xFE6B),
  (0xFF01, 0xFF60),
  (0xFFE0, 0xFFE6),
  (0x16FE0, 0x16FE4),
  (0x17000, 0x187F7),
  (0x18800, 0x18CD5),
  (0x1B000, 0x1B122),
  (0x1B150, 0x1B152),
  (0x1B164, 0x1B167),
  (0x1B170, 0x1B2FB),
  (0x1F004, 0x1F004),
  (0x1F0CF, 0x1F0CF),
  (0x1F18E, 0x1F18E),
  (0x1F191, 0x1F19A),
  (0x1F200, 0x1F202),
  (0x1F210, 0x1F23B),
  (0x1F240, 0x1F248),
  (0x1F250, 0x1F251),
  (0x1F260, 0x1F265),
  (0x1F300, 0x1F64F),
  (0x1F680, 0x1F6FF),
  (0x1F7E0, 0x1F7EB),
  (0x1F900, 0x1FAFF),
  (0x20000, 0x2FFFD),
  (0x30000, 0x3FFFD),
]

///|
fn in_ranges(cp : Int32, ranges : ReadOnlyArray[(Int32, Int32)]) -> Bool {
  let mut lo : Int32 = 0
  let mut hi : Int32 = ranges.length() - 1
  while lo <= hi {
    let mid = lo + (hi - lo) / 2
    let (start, end) = ranges[mid]
    if cp < start {
      hi = mid - 1
    } else if cp > end {
      lo = mid + 1
    } else {
      return true
    }
  }
  false
}

///|
/// Return the terminal cell width of one Unicode scalar (`0`, `1`, or `2`).
pub fn char_display_width(ch : Char) -> Int32 {
  let cp = ch.to_int()
  if cp >= 0x20 && cp <= 0x7E {
    return 1
  }
  if in_ranges(cp, zero_width_ranges) {
    return 0
  }
  if in_ranges(cp, wide_ranges) {
    return 2
  }
  1
}

///|
/// Return the terminal cell width of `text`, expanding tabs to `tab_width` stops.
pub fn display_width(
  text : StringView,
  tab_width~ : TabWidth = TabWidth::default(),
) -> Int32 {
  let tw = tab_width.value()
  let mut col : Int32 = 0
  for ch in text {
    if ch == '\t' {
      col = col + (tw - col % tw)
    } else {
      col = col + char_display_width(ch)
    }
  }
  col
}

///|
/// Compute the 0-based visual terminal column of a 0-based UTF-16 offset within
/// a single line `line_text`, expanding tabs to `tab_width` stops.
pub fn visual_column_of_utf16(
  line_text : StringView,
  utf16_col : Int32,
  tab_width~ : TabWidth = TabWidth::default(),
) -> Int32 {
  let tw = tab_width.value()
  let limit = if utf16_col < 0 {
    0
  } else if utf16_col > line_text.length() {
    line_text.length()
  } else {
    utf16_col
  }
  let mut col : Int32 = 0
  let mut i : Int32 = 0
  while i < limit {
    let cu = line_text.code_unit_at(i).to_int()
    if cu == 0x09 {
      col = col + (tw - col % tw)
      i = i + 1
    } else if cu >= 0xD800 && cu <= 0xDBFF && i + 1 < line_text.length() {
      let lo = line_text.code_unit_at(i + 1).to_int()
      if lo >= 0xDC00 && lo <= 0xDFFF {
        let cp = 0x10000 + ((cu - 0xD800) << 10) + (lo - 0xDC00)
        col = col + char_display_width(cp.unsafe_to_char())
        i = i + 2
      } else {
        col = col + 1
        i = i + 1
      }
    } else {
      col = col + char_display_width(cu.unsafe_to_char())
      i = i + 1
    }
  }
  col
}
