///|
/// The rule of a hub URL that a text breaks.
#derive(Eq, Debug)
pub(all) enum HubUrlRule {
  /// The URL does not start with `http://` or `https://`.
  NotHttp
  /// The URL has no host.
  NoHost
  /// The URL has a fragment, which a request cannot carry.
  Fragment
  /// The URL holds a space or a control character.
  CharNotAllowed(Char)
}

///|
pub extend HubUrlRule with Eq::{equal, not_equal}

///|
pub extend HubUrlRule with @debug.Debug::{to_repr}

///|
/// A text that is not the URL of a hub.
#derive(Eq, Debug)
pub suberror HubUrlError {
  InvalidHubUrl(text~ : String, rule~ : HubUrlRule)
}

///|
pub extend HubUrlError with Eq::{equal, not_equal}

///|
pub extend HubUrlError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn HubUrlError::message(self : HubUrlError) -> String {
  let InvalidHubUrl(text~, rule~) = self
  let reason = match rule {
    NotHttp => "it must start with http:// or https://"
    NoHost => "it has no host"
    Fragment => "a fragment is not allowed"
    CharNotAllowed(char) =>
      "the character \{char.to_string().escape()} is not allowed"
  }
  "Invalid hub URL \{text.escape()}: \{reason}"
}

///|
pub impl Show for HubUrlError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend HubUrlError with Show::{output, to_string}

///|
/// The URL of a hub, for example `http://127.0.0.1:5000/chat`. A query of the URL
/// goes to the negotiate request and to the WebSocket.
#derive(Eq, Debug)
pub struct HubUrl {
  priv secure : Bool
  /// The host, the port and the path, with no `/` at the end.
  priv place : String
  /// The query with no `?`, or an empty text.
  priv query : String
}

///|
pub extend HubUrl with Eq::{equal, not_equal}

///|
pub extend HubUrl with @debug.Debug::{to_repr}

///|
/// Parse the URL of a hub.
pub fn HubUrl::parse(text : String) -> HubUrl raise HubUrlError {
  let invalid = (rule : HubUrlRule) => InvalidHubUrl(text~, rule~)
  for char in text {
    guard !char.is_whitespace() && char.to_int() > 0x20 && char.to_int() != 0x7F else {
      raise invalid(CharNotAllowed(char))
    }
  }
  guard !text.contains("#") else { raise invalid(Fragment) }
  let (secure, rest) = if text.has_prefix("https://") {
    (true, text["https://".length():].to_owned())
  } else if text.has_prefix("http://") {
    (false, text["http://".length():].to_owned())
  } else {
    raise invalid(NotHttp)
  }
  let (place, query) = match rest.find("?") {
    Some(at) => (rest[:at].to_owned(), rest[at + 1:].to_owned())
    None => (rest, "")
  }
  let host = match place.find("/") {
    Some(at) => place[:at].to_owned()
    None => place
  }
  guard !host.is_empty() && !host.has_prefix(":") else { raise invalid(NoHost) }
  { secure, place: place.trim_end(chars="/").to_owned(), query, }
}

///|
/// The hub URL as text.
pub impl Show for HubUrl with fn output(self, logger) {
  logger.write_string(if self.secure { "https://" } else { "http://" })
  logger.write_string(self.place)
  if !self.query.is_empty() {
    logger.write_char('?')
    logger.write_string(self.query)
  }
}

///|
pub extend HubUrl with Show::{output, to_string}

///|
/// The URL of the negotiate request with version 1.
pub fn HubUrl::negotiate(self : HubUrl) -> String {
  let scheme = if self.secure { "https" } else { "http" }
  let query = if self.query.is_empty() { "" } else { "&" + self.query }
  "\{scheme}://\{self.place}/negotiate?negotiateVersion=1\{query}"
}

///|
/// The WebSocket URL with the query value `id` when it is given, and
/// `access_token` when it is given. The text holds secrets, so do not show it.
pub fn HubUrl::websocket(
  self : HubUrl,
  id? : String,
  access_token? : @signalr.AccessToken,
) -> String {
  let values = []
  if !self.query.is_empty() {
    values.push(self.query)
  }
  if id is Some(text) {
    values.push("id=" + encode_component(text))
  }
  if access_token is Some(token) {
    values.push("access_token=" + encode_component(token.expose()))
  }
  let scheme = if self.secure { "wss" } else { "ws" }
  let query = if values.is_empty() { "" } else { "?" + values.join("&") }
  "\{scheme}://\{self.place}\{query}"
}

///|
/// Percent-encode every character that is not unreserved in a URL component.
fn encode_component(text : String) -> String {
  let out = StringBuilder()
  for char in text {
    if char.is_ascii_alphabetic() ||
      char.is_ascii_digit() ||
      char == '-' ||
      char == '.' ||
      char == '_' ||
      char == '~' {
      out.write_char(char)
    } else {
      for byte in @utf8.encode(char.to_string()) {
        out.write_char('%')
        out.write_string(byte.to_hex().to_upper())
      }
    }
  }
  out.to_string()
}
