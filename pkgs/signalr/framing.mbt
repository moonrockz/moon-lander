///|
/// The record separator `0x1E` that ends each message of the JSON hub protocol.
pub let record_separator : Char = '\u{1E}'

///|
/// The text of the messages that arrived on a connection and do not end yet. The
/// value is immutable: `push` gives a new buffer.
#derive(Eq, Debug)
pub struct FrameBuffer {
  priv pending : String
}

///|
pub extend FrameBuffer with Eq::{equal, not_equal}

///|
pub extend FrameBuffer with @debug.Debug::{to_repr}

///|
/// The buffer with no text.
pub fn FrameBuffer::empty() -> FrameBuffer {
  { pending: "", }
}

///|
/// Add the text of one frame. The result gives the new buffer and the complete
/// messages, in order, without their record separators. An incomplete trailing
/// message stays in the buffer until more text arrives.
pub fn FrameBuffer::push(
  self : FrameBuffer,
  text : StringView,
) -> (FrameBuffer, Array[String]) {
  let all = self.pending + text.to_owned()
  let messages = []
  let mut start = 0
  let mut i = 0
  for char in all {
    let width = if char.to_int() > 0xFFFF { 2 } else { 1 }
    if char == record_separator {
      messages.push(all[start:i].to_owned())
      start = i + 1
    }
    i += width
  }
  ({ pending: all[start:].to_owned(), }, messages)
}

///|
/// The length, in UTF-16 code units, of the text that waits for its record
/// separator.
pub fn FrameBuffer::pending_length(self : FrameBuffer) -> Int32 {
  self.pending.length()
}

///|
/// The text of one message followed by the record separator.
pub fn frame(text : StringView) -> String {
  text.to_owned() + record_separator.to_string()
}

///|
/// The length, in UTF-8 bytes, of the text that waits for its record separator.
pub fn FrameBuffer::pending_utf8_length(self : FrameBuffer) -> Int32 {
  utf8_length(self.pending)
}
