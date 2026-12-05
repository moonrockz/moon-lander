///|
/// The longest line of standard error that the host logs whole: 8 KiB.
let longest_line : Int32 = 8192

///|
/// The mark at the end of a line that the host cut.
let cut_mark : String = " [cut]"

///|
/// Splits the bytes of standard error into lines. A line ends at `\n`, and a `\r` before
/// it goes. A line of more than 8 KiB gives its first 8 KiB and a mark, and the cutter
/// keeps no more of it.
priv struct LineCutter {
  line : Array[Byte]
  mut cut : Bool
}

///|
fn LineCutter::new() -> LineCutter {
  { line: [], cut: false, }
}

///|
/// The text of the line so far, and a new empty line.
fn LineCutter::take(self : LineCutter) -> String {
  let mut end = self.line.length()
  if !self.cut && end > 0 && self.line[end - 1] == b'\r' {
    end -= 1
  }
  let text = @utf8.decode_lossy(Bytes::from_array(self.line[:end])[:])
  let cut = self.cut
  self.line.clear()
  self.cut = false
  if cut {
    text + cut_mark
  } else {
    text
  }
}

///|
/// The lines that end in `chunk`.
fn LineCutter::feed(self : LineCutter, chunk : BytesView) -> Array[String] {
  let lines = []
  for byte in chunk {
    if byte == b'\n' {
      lines.push(self.take())
    } else if self.line.length() < longest_line {
      self.line.push(byte)
    } else {
      self.cut = true
    }
  }
  lines
}

///|
/// The last line, when the stream ends with no `\n` after it.
fn LineCutter::finish(self : LineCutter) -> String? {
  if self.line.is_empty() && !self.cut {
    None
  } else {
    Some(self.take())
  }
}
