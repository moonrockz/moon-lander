///|
/// Deterministic xorshift32 generator for seeded property tests.
priv struct Rng {
  mut state : UInt32
}

///|
fn Rng::new(seed : UInt32) -> Rng {
  { state: if seed == 0 { 0x9E3779B9U } else { seed }, }
}

///|
fn Rng::next_u32(self : Rng) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
fn Rng::next_int(self : Rng, bound : Int32) -> Int32 {
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
let sample_atoms : ReadOnlyArray[String] = [
  "a", "Z", " ", "\t", "\n", "\r\n", "\r", "é", "界", "😀", "e\u0301", "—",
]

///|
fn gen_source_string(rng : Rng, max_atoms : Int32) -> String {
  let count = rng.next_int(max_atoms + 1)
  let buf = StringBuilder()
  for _ in 0..<count {
    buf.write_string(sample_atoms[rng.next_int(sample_atoms.length())])
  }
  buf.to_string()
}

///|
/// Property law: seed=0xD1A60001, cases=64, max_atoms=24.
/// Every scalar boundary round-trips between ByteOffset, Utf16Offset, and LineCol
/// across all three ColumnUnits and preserves monotonicity.
test "law: SourceText coordinate conversions round-trip and stay monotonic" {
  let rng = Rng::new(0xD1A60001U)
  for _ in 0..<64 {
    let text = gen_source_string(rng, 24)
    let src = @span.SourceText::new(text)
    let mut prev_u16 : Int32 = -1
    let mut prev_byte : Int32 = -1
    let mut u : Int32 = 0
    while u <= src.utf16_len() {
      let u_off = @span.Utf16Offset::parse(u)
      let b_off = src.utf16_to_byte(u_off)
      let u_back = src.byte_to_utf16(b_off)
      assert_eq(u_back, u_off)
      assert_true(b_off.value() >= prev_byte)
      assert_true(u_back.value() >= prev_u16)
      prev_byte = b_off.value()
      prev_u16 = u_back.value()
      for unit in [@span.Utf16, @span.Scalar, @span.Utf8Byte] {
        let lc_from_b = src.byte_to_line_col(b_off, unit)
        let lc_from_u = src.utf16_to_line_col(u_off, unit)
        assert_eq(lc_from_b, lc_from_u)
      }
      if u == src.utf16_len() {
        break
      }
      let cu = text.code_unit_at(u).to_int()
      if cu >= 0xD800 &&
        cu <= 0xDBFF &&
        u + 1 < text.length() &&
        text.code_unit_at(u + 1).to_int() >= 0xDC00 &&
        text.code_unit_at(u + 1).to_int() <= 0xDFFF {
        u = u + 2
      } else {
        u = u + 1
      }
    }
    // Past-EOF offsets always clamp cleanly to the end of the source
    let clamped_b = src.byte_to_utf16(
      @span.ByteOffset::parse(src.byte_len().value() + 100),
    )
    assert_eq(clamped_b.value(), src.utf16_len())
  }
}

///|
/// Property law: seed=0xD1A60002, cases=64, max_atoms=20.
/// Display width of any line is non-negative and monotonic with UTF-16 prefix length.
test "law: visual_column_of_utf16 is non-negative and monotonic" {
  let rng = Rng::new(0xD1A60002U)
  let line_atoms : ReadOnlyArray[String] = [
    "a", " ", "\t", "é", "界", "😀", "e\u0301",
  ]
  for _ in 0..<64 {
    let count = rng.next_int(21)
    let buf = StringBuilder()
    for _ in 0..<count {
      buf.write_string(line_atoms[rng.next_int(line_atoms.length())])
    }
    let line = buf.to_string()
    let mut prev : Int32 = 0
    for i in 0..<=line.length() {
      let col = @span.visual_column_of_utf16(line, i)
      assert_true(col >= prev)
      prev = col
    }
    assert_eq(prev, @span.display_width(line))
  }
}
