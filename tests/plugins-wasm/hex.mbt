///|
/// Decode the hex digits of `guests.generated.mbt`. Each other character, such
/// as a line end, is skipped.
fn hex(text : String) -> Bytes {
  let digits = text
    .iter()
    .filter(c => c is ('0'..<='9' | 'a'..<='f'))
    .map(c => {
      if c is ('0'..<='9') {
        c.to_int() - '0'.to_int()
      } else {
        c.to_int() - 'a'.to_int() + 10
      }
    })
    .collect()
  Bytes::makei(digits.length() / 2, i => {
    (digits[2 * i] * 16 + digits[2 * i + 1]).to_byte()
  })
}
