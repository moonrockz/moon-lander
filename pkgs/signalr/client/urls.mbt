///|
/// The negotiate URL of the hub URL `hub`, for example
/// `http://127.0.0.1:5000/chat` gives
/// `http://127.0.0.1:5000/chat/negotiate?negotiateVersion=1`. A query of the hub
/// URL stays after the path.
pub fn negotiate_url(hub : String) -> String {
  let (path, query) = match hub.find("?") {
    Some(at) => (hub[:at].to_owned(), "&" + hub[at + 1:].to_owned())
    None => (hub, "")
  }
  let path = path.trim_end(chars="/").to_owned()
  "\{path}/negotiate?negotiateVersion=1\{query}"
}

///|
/// The WebSocket URL of the hub URL `hub`: `http` becomes `ws` and `https`
/// becomes `wss`, with the query value `id` when it is given, and
/// `access_token` when it is given.
pub fn websocket_url(
  hub : String,
  id? : String,
  access_token? : String,
) -> String {
  let base = if hub.has_prefix("https://") {
    "wss://" + hub["https://".length():].to_owned()
  } else if hub.has_prefix("http://") {
    "ws://" + hub["http://".length():].to_owned()
  } else {
    hub
  }
  let values = []
  if id is Some(text) {
    values.push("id=" + encode_component(text))
  }
  if access_token is Some(text) {
    values.push("access_token=" + encode_component(text))
  }
  guard !values.is_empty() else { return base }
  let separator = if base.contains("?") { "&" } else { "?" }
  base + separator + values.join("&")
}

///|
/// Percent-encode every character that is not unreserved in a URL component.
fn encode_component(text : String) -> String {
  let out = StringBuilder()
  let hex = "0123456789ABCDEF"
  for char in text {
    let code = char.to_int()
    if (char >= 'a' && char <= 'z') ||
      (char >= 'A' && char <= 'Z') ||
      (char >= '0' && char <= '9') ||
      char == '-' ||
      char == '.' ||
      char == '_' ||
      char == '~' {
      out.write_char(char)
    } else {
      for byte in utf8_bytes(code) {
        out.write_char('%')
        out.write_char(hex[byte >> 4].to_char().unwrap())
        out.write_char(hex[byte & 15].to_char().unwrap())
      }
    }
  }
  out.to_string()
}

///|
fn utf8_bytes(code : Int32) -> Array[Int32] {
  if code < 0x80 {
    [code]
  } else if code < 0x800 {
    [0xC0 | (code >> 6), 0x80 | (code & 0x3F)]
  } else if code < 0x10000 {
    [0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F)]
  } else {
    [
      0xF0 | (code >> 18),
      0x80 | ((code >> 12) & 0x3F),
      0x80 | ((code >> 6) & 0x3F),
      0x80 | (code & 0x3F),
    ]
  }
}
