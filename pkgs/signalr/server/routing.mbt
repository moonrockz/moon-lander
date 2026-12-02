///|
/// The route of an HTTP request to the hub endpoint.
#derive(Eq, Debug)
pub(all) enum Route {
  /// `POST {endpoint}/negotiate` with the negotiate version that the server
  /// answers with: 0 when the request gives none, else at most 1.
  Negotiate(Int32)
  /// A request at `{endpoint}`, with the `id` query value when it has one.
  Connect(String?)
  /// Another path.
  NotFound
  /// The negotiate path with another method than `POST`.
  MethodNotAllowed
}

///|
pub extend Route with Eq::{equal, not_equal}

///|
pub extend Route with @debug.Debug::{to_repr}

///|
/// The path and the query values of a request target, for example
/// `/chat?id=abc`. Query values are percent-decoded; a value that does not
/// decode is kept as it is.
pub fn split_target(target : String) -> (String, Map[String, String]) {
  let query : Map[String, String] = Map([])
  guard target.find("?") is Some(at) else { return (target, query) }
  let path = target[:at].to_owned()
  for part in target[at + 1:].split("&") {
    guard !part.is_empty() else { continue }
    let (key, value) = match part.find("=") {
      Some(eq) => (part[:eq].to_owned(), part[eq + 1:].to_owned())
      None => (part.to_owned(), "")
    }
    let decode = (text : String) => {
      let spaced = text.replace_all(old="+", new=" ")
      @percent.decode(spaced) catch {
        _ => spaced
      }
    }
    let key = decode(key)
    if !query.contains(key) {
      query[key] = decode(value)
    }
  }
  (path, query)
}

///|
/// The route of a request with the method `method` and the target `target`
/// for the hub at `endpoint`.
pub fn route(
  endpoint : @signalr.EndpointPath,
  method_ : @http.RequestMethod,
  target : String,
) -> Route {
  let (path, query) = split_target(target)
  if path == endpoint.negotiate() {
    guard method_ is Post else { return MethodNotAllowed }
    let version = match query.get("negotiateVersion") {
      None => 0
      Some(text) =>
        match (Some(small_int(text)) catch { _ => None }) {
          Some(n) if n >= 1 => 1
          _ => 0
        }
    }
    return Negotiate(version)
  }
  if path == endpoint.to_string() {
    return Connect(query.get("id"))
  }
  NotFound
}

///|
/// Parse a decimal integer with no sign.
fn small_int(text : String) -> Int32 raise {
  guard !text.is_empty() && text.length() <= 9 else {
    fail("not a small integer")
  }
  let mut value = 0
  for char in text {
    guard char >= '0' && char <= '9' else { fail("not a digit") }
    value = value * 10 + (char.to_int() - '0'.to_int())
  }
  value
}
