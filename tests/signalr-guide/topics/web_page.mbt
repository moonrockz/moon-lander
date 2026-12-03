///|
/// Admit only requests to this site, from this site or from no web page.
pub fn same_site(request : @server.HttpRequest) -> @server.Admission {
  match (request.header("Host"), request.header("Origin")) {
    (Some("127.0.0.1:5080"), None | Some("http://127.0.0.1:5080")) => Admit
    _ => Deny("the request is from another site")
  }
}

///|
/// Answer each path that is not of the hub.
pub fn site(request : @server.HttpRequest) -> @server.HttpReply raise {
  match (request.method_(), request.path()) {
    (Get | Head, "/") =>
      @server.HttpReply::new(
        200,
        headers=[("Content-Type", "text/html; charset=utf-8")],
        body=@utf8.encode(page),
      )
    _ => @server.HttpReply::not_found()
  }
}

///|
pub fn site_options() -> @server.ServerOptions raise {
  @server.ServerOptions::new(
    @signalr.EndpointPath::parse("/chat"),
    admit=same_site,
    fallback=request => site(request),
  )
}

///|
let page : String =
  #|<!doctype html>
  #|<title>Chat</title>
  #|<p>The page and its hub have one origin.</p>
