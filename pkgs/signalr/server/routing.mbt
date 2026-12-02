///|
/// The route of an HTTP request to the hub endpoint.
#derive(Eq, Debug)
pub(all) enum Route {
  /// `POST {endpoint}/negotiate` with the negotiate version that the server
  /// answers with: version 0 when the request gives none, and version 1 for each
  /// later version.
  Negotiate(@signalr.NegotiateVersion)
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
    let version : @signalr.NegotiateVersion = match
      query.get("negotiateVersion") {
      None => Version0
      Some(text) => if is_positive(text) { Version1 } else { Version0 }
    }
    return Negotiate(version)
  }
  if path == endpoint.to_string() {
    return Connect(query.get("id"))
  }
  NotFound
}

///|
/// True for decimal digits that are not all zero.
fn is_positive(text : String) -> Bool {
  text.iter().all(char => char >= '0' && char <= '9') &&
  text.iter().any(char => char != '0')
}
