///|
/// One HTTP request to the server, for the `admit` check and the `fallback`
/// handler of `ServerOptions`. A test makes one with no socket.
pub struct HttpRequest {
  priv method_ : @http.RequestMethod
  priv path : String
  priv query : Map[String, String]
  priv headers : @http.Headers
}

///|
/// The request with the method `method_`, the target `target`, for example
/// `/app.js?v=2`, and the headers `headers`. The values of a name that repeats are
/// one value with commas, as in a request from a client.
pub fn HttpRequest::new(
  method_ : @http.RequestMethod,
  target : String,
  headers~ : ArrayView[(String, String)] = [],
) -> HttpRequest {
  let map : @http.Headers = Map([])
  for pair in headers {
    let name = @http.CaseInsensitiveString(pair.0)
    map[name] = match map.get(name) {
      Some(value) => "\{value},\{pair.1}"
      None => pair.1
    }
  }
  let (path, query) = split_target(target)
  { method_, path, query, headers: map, }
}

///|
fn HttpRequest::of(request : @http.RequestHeader) -> HttpRequest {
  let (path, query) = split_target(request.path)
  { method_: request.meth, path, query, headers: request.headers, }
}

///|
/// The method.
pub fn HttpRequest::method_(self : HttpRequest) -> @http.RequestMethod {
  self.method_
}

///|
/// The path as the client sent it, with no query and no percent-decoding.
pub fn HttpRequest::path(self : HttpRequest) -> String {
  self.path
}

///|
/// The percent-decoded query value `name`. For a name that repeats, the first
/// value counts.
pub fn HttpRequest::query(self : HttpRequest, name : String) -> String? {
  self.query.get(name)
}

///|
/// The value of the header `name`, in any case. The values of a header that the
/// client sent more than once are one value with commas.
pub fn HttpRequest::header(self : HttpRequest, name : String) -> String? {
  self.headers.get(@http.CaseInsensitiveString(name))
}

///|
/// The answer of the `admit` check of `ServerOptions`.
#derive(Eq, Debug)
pub(all) enum Admission {
  /// The server handles the request.
  Admit
  /// The server replies `403 Forbidden`. The reason goes to the log and not to the
  /// client. The server removes the bearer token and the query values `access_token`
  /// and `id` from it. Do not put another secret in it, for example a cookie.
  Deny(String)
}

///|
pub extend Admission with Eq::{equal, not_equal}

///|
pub extend Admission with @debug.Debug::{to_repr}

///|
/// A value that is not an HTTP reply. No case holds a header value, which can be a
/// secret.
#derive(Eq, Debug)
pub suberror HttpReplyError {
  /// The status is not from 200 to 599.
  InvalidStatus(Int32)
  /// A reply with this status has no body: 204, 205 and 304.
  BodyNotAllowed(status~ : Int32)
  /// The header name is empty or has a character that is not permitted.
  InvalidHeaderName(String)
  /// The value of the header `name` has a character that is not printable ASCII, a
  /// space or a tab.
  InvalidHeaderValue(name~ : String)
  /// The server sets this header.
  ReservedHeader(String)
  /// The header is there two times.
  DuplicateHeader(String)
}

///|
pub extend HttpReplyError with Eq::{equal, not_equal}

///|
pub extend HttpReplyError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn HttpReplyError::message(self : HttpReplyError) -> String {
  match self {
    InvalidStatus(status) =>
      "Invalid reply status \{status}: use a status from 200 to 599"
    BodyNotAllowed(status~) => "A reply with the status \{status} has no body"
    InvalidHeaderName(name) => "Invalid header name \{name.escape()}"
    InvalidHeaderValue(name~) =>
      "Invalid value of the header \{name}: use printable ASCII, spaces and tabs"
    ReservedHeader(name) => "The server sets the header \{name}"
    DuplicateHeader(name) => "The header \{name} is there two times"
  }
}

///|
pub impl Show for HttpReplyError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend HttpReplyError with Show::{output, to_string}

///|
/// The reply of the `fallback` handler of `ServerOptions`: a status, headers and a
/// full body.
pub struct HttpReply {
  priv status : Int32
  priv headers : @http.Headers
  priv body : Bytes
}

///|
/// The headers that the server sets, in lower case.
let reserved_headers : ReadOnlyArray[String] = [
  "connection", "content-length", "host", "keep-alive", "transfer-encoding", "upgrade",
]

///|
/// The reply with the status `status`. The server adds `Content-Length`, and it
/// sends no body for a `HEAD` request. Each header is there at most one time, so a
/// reply sets at most one cookie.
pub fn HttpReply::new(
  status : Int32,
  headers~ : ArrayView[(String, String)] = [],
  body~ : Bytes = b"",
) -> HttpReply raise HttpReplyError {
  guard status >= 200 && status <= 599 else { raise InvalidStatus(status) }
  guard body.length() == 0 || !(status is (204 | 205 | 304)) else {
    raise BodyNotAllowed(status~)
  }
  let map : @http.Headers = Map([])
  for pair in headers {
    let (name, value) = pair
    guard !name.is_empty() && name.iter().all(is_header_name_char) else {
      raise InvalidHeaderName(name)
    }
    guard value.iter().all(c => c == '\t' || (c >= ' ' && c <= '~')) else {
      raise InvalidHeaderValue(name~)
    }
    guard !reserved_headers.contains(name.to_lower()) else {
      raise ReservedHeader(name)
    }
    let key = @http.CaseInsensitiveString(name)
    guard !map.contains(key) else { raise DuplicateHeader(name) }
    map[key] = value
  }
  { status, headers: map, body, }
}

///|
/// The reply `404 Not Found` with no body, which a server with no `fallback` gives
/// for a path that is not of the hub.
pub fn HttpReply::not_found() -> HttpReply {
  { status: 404, headers: Map([]), body: b"", }
}

///|
/// The status.
pub fn HttpReply::status(self : HttpReply) -> Int32 {
  self.status
}

///|
/// The value of the header `name`, in any case.
pub fn HttpReply::header(self : HttpReply, name : String) -> String? {
  self.headers.get(@http.CaseInsensitiveString(name))
}

///|
/// The body.
pub fn HttpReply::body(self : HttpReply) -> Bytes {
  self.body
}

///|
/// A token character of RFC 9110.
fn is_header_name_char(char : Char) -> Bool {
  (char >= 'a' && char <= 'z') ||
  (char >= 'A' && char <= 'Z') ||
  (char >= '0' && char <= '9') ||
  "!#$%&'*+-.^_`|~".contains_char(char)
}

///|
/// The reason phrase of a status that a page server often gives. Other statuses
/// have an empty phrase, which HTTP permits.
fn reason_phrase(status : Int32) -> String {
  match status {
    200 => "OK"
    204 => "No Content"
    205 => "Reset Content"
    301 => "Moved Permanently"
    302 => "Found"
    303 => "See Other"
    304 => "Not Modified"
    307 => "Temporary Redirect"
    308 => "Permanent Redirect"
    400 => "Bad Request"
    401 => "Unauthorized"
    403 => "Forbidden"
    404 => "Not Found"
    405 => "Method Not Allowed"
    500 => "Internal Server Error"
    503 => "Service Unavailable"
    _ => ""
  }
}
