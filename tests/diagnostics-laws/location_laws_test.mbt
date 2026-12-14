///|
/// Property law: seed=0xD1A60003, cases=128, max_len=20.
/// RFC 6901 token escaping round-trips every generated string including `~`, `/`, `~0`, `~1`, and Unicode.
test "law: RFC 6901 token escape and unescape round-trip losslessly" {
  let rng = Rng::new(0xD1A60003U)
  let tokens : ReadOnlyArray[String] = [
    "a", "0", "1", "~", "/", "~0", "~1", "界", "😀", " ", "",
  ]
  for _ in 0..<128 {
    let count = rng.next_int(15)
    let buf = StringBuilder()
    for _ in 0..<count {
      buf.write_string(tokens[rng.next_int(tokens.length())])
    }
    let raw = buf.to_string()
    let escaped = @location.escape_json_pointer_token(raw)
    assert_true(!escaped.contains("/"))
    assert_eq(@location.unescape_json_pointer_token(escaped), Some(raw))
  }
  assert_eq(@location.unescape_json_pointer_token("~"), None)
  assert_eq(@location.unescape_json_pointer_token("~2"), None)
}
