///|
/// The report of a server stop.
#derive(Eq, Debug)
pub(all) struct DrainReport {
  /// The connections that were open when the stop began.
  connections : Int32
  /// The calls that the drain cancelled at the drain time limit.
  cancelled : Int32
}

///|
pub extend DrainReport with Eq::{equal, not_equal}

///|
pub extend DrainReport with @debug.Debug::{to_repr}

///|
/// A SignalR hub server on `moonbitlang/core/async` HTTP and WebSocket (design
/// SRV-1). It runs on native and on wasm under Moonrun.
pub struct Server {
  priv options : ServerOptions
  priv service : HubService
  priv entropy : Entropy
  priv http : @http.Server
  priv negotiations : Ref[Negotiations]
  priv sessions : Map[Int32, @aqueue.Queue[SessionEvent]]
  priv ends : @aqueue.Queue[SessionEnd]
  priv next_session : Ref[Int32]
  priv stopping : Ref[Bool]
}

///|
/// Bind a server for `service` to `address`, for example `127.0.0.1:5000`.
/// Port 0 binds a free port; `address` of the result gives it. A bind that the
/// platform or a Moonrun policy refuses raises `BindFailed` with the address.
pub async fn Server::bind(
  address : String,
  options : ServerOptions,
  service : HubService,
  entropy~ : Entropy = Entropy::platform(),
) -> Server raise ServerError {
  let addr = @socket.Addr::parse(address) catch {
    error => raise BindFailed(address~, detail=error.to_string())
  }
  let http = @http.Server(addr, reuse_addr=true) catch {
    error => raise BindFailed(address~, detail=error.to_string())
  }
  {
    options,
    service,
    entropy,
    http,
    negotiations: Ref(Negotiations::new(options.negotiate_timeout)),
    sessions: Map([]),
    ends: @aqueue.Queue(kind=Unbounded),
    next_session: Ref(0),
    stopping: Ref(false),
  }
}

///|
/// The bound address, with the port that the platform chose for port 0.
pub fn Server::address(self : Server) -> String {
  self.http.local_addr().to_string()
}

///|
fn header(request : @http.RequestHeader, name : String) -> String? {
  request.headers.get(@http.CaseInsensitiveString(name))
}

///|
/// Tell the program about a reply, with a redacted request target.
fn Server::replied(
  self : Server,
  request : @http.RequestHeader,
  status : Int32,
) -> Unit {
  (self.options.on_event)(
    Replied(
      method_=request.meth.to_string(),
      target=@signalr.redact_target(request.path),
      status~,
    ),
  )
}

///|
/// Skip the request body, reply, and tell the program.
async fn Server::respond(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
  code : Int32,
  reason : String,
  body? : String,
) -> Unit {
  conn.skip_request_body()
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  let bytes = @utf8.encode(body.unwrap_or(""))
  if body is Some(_) {
    headers[@http.CaseInsensitiveString("Content-Type")] = "application/json"
  }
  headers[@http.CaseInsensitiveString("Content-Length")] = bytes
    .length()
    .to_string()
  self.replied(request, code)
  conn.send_response(code, reason, extra_headers=headers)
  conn.write(bytes)
  conn.end_response()
}

///|
/// The result of the authentication of a request.
priv enum Access {
  Granted(@signalr.Identity)
  Denied(code~ : Int32, reason~ : String)
}

///|
/// The access token text of a request: the bearer header, or the
/// `access_token` query value when the request has no bearer header.
fn token_text(request : @http.RequestHeader) -> String? {
  if header(request, "Authorization") is Some(value) {
    let value = value.trim(chars=" ").to_owned()
    if value.length() > 7 && value[:7].to_owned().to_lower() == "bearer " {
      return Some(value[7:].trim(chars=" ").to_owned())
    }
  }
  split_target(request.path).1.get("access_token")
}

///|
/// Authenticate a request and apply the policy for every connection.
async fn Server::access(self : Server, request : @http.RequestHeader) -> Access {
  let identity = match self.options.authenticate {
    None => @signalr.Identity::anonymous()
    Some(authenticate) => {
      let text = token_text(request)
      let refuse = (reason : String) => {
        // The reason comes from the program and can hold the token.
        let reason = match text {
          Some(secret) if !secret.is_empty() =>
            reason.replace_all(old=secret, new="[REDACTED]")
          _ => reason
        }
        (self.options.on_event)(
          Refused(target=@signalr.redact_target(request.path), reason~),
        )
        Access::Denied(code=401, reason="Unauthorized")
      }
      let token = match text {
        None => None
        Some(text) =>
          Some(
            @signalr.AccessToken::parse(text) catch {
              error => return refuse(error.message())
            },
          )
      }
      authenticate({ token, }) catch {
        @signalr.AuthRejected(reason) => return refuse(reason)
        error => {
          ignore(refuse("the authenticator failed: \{error}"))
          return Denied(code=500, reason="Internal Server Error")
        }
      }
    }
  }
  if (self.options.authorize)(identity) {
    Granted(identity)
  } else {
    Denied(code=403, reason="Forbidden")
  }
}

///|
/// Serve requests until `stop` ends the server.
pub async fn Server::run(self : Server) -> Unit {
  self.http.run_forever(allow_failure=true, (request, conn) => {
    self.handle(request, conn)
  }) catch {
    _ => ()
  }
}

///|
async fn Server::handle(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> Unit {
  let stopping = () => self.respond(request, conn, 503, "Service Unavailable")
  match route(self.options.endpoint, request.meth, request.path) {
    NotFound => self.respond(request, conn, 404, "Not Found")
    MethodNotAllowed => self.respond(request, conn, 405, "Method Not Allowed")
    Negotiate(version) => {
      guard !self.stopping.val else { return stopping() }
      match self.access(request) {
        Denied(code~, reason~) => self.respond(request, conn, code, reason)
        Granted(identity) => {
          let connection = self.entropy.connection(version)
          let now = @async.now()
          self.negotiations.val = self.negotiations.val
            .expire(now)
            .add(connection, identity, now)
          let response : @signalr.NegotiateResponse = Connection(connection)
          self.respond(request, conn, 200, "OK", body=response.to_json_text())
        }
      }
    }
    Connect(id) => {
      let upgrade = header(request, "Upgrade").map(text => text.to_lower())
      guard upgrade == Some("websocket") else {
        return self.respond(request, conn, 400, "Bad Request")
      }
      guard !self.stopping.val else { return stopping() }
      match id {
        Some(key) => {
          let (next, lookup) = self.negotiations.val.attach(key, @async.now())
          self.negotiations.val = next
          match lookup {
            Found(connection, identity) => {
              defer {
                self.negotiations.val = self.negotiations.val.remove(key)
              }
              self.serve(request, conn, connection.connection_id, identity)
            }
            NotFound => self.respond(request, conn, 404, "Not Found")
            InUse => self.respond(request, conn, 409, "Conflict")
          }
        }
        None =>
          // A client that skips negotiation.
          match self.access(request) {
            Denied(code~, reason~) => self.respond(request, conn, code, reason)
            Granted(identity) =>
              self.serve(
                request,
                conn,
                self.entropy.connection(0).connection_id,
                identity,
              )
          }
      }
    }
  }
}

///|
/// Open the WebSocket of a connection and run its session.
async fn Server::serve(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
  id : @signalr.ConnectionId,
  identity : @signalr.Identity,
) -> Unit {
  let ws = @websocket.Conn::from_http_server(request, conn)
  self.replied(request, 101)
  let number = self.next_session.val
  self.next_session.val += 1
  let connection = Connection::new(id, identity, self.options.outgoing_messages)
  self.sessions[number] = connection.events
  if self.stopping.val {
    // The stop began while the WebSocket opened.
    put_now(connection.events, Drain(@async.now()))
  }
  let end = Ref({ cancelled: 0, })
  defer {
    self.sessions.remove(number)
    put_now(self.ends, end.val)
  }
  end.val = run_session(ws, connection, self.options, self.service)
}

///|
/// Stop the server with a graceful drain: refuse new connections and calls,
/// wait for the open calls until `drain_limit`, then send a Close message to
/// each connection and end it. Gives the number of connections and of the calls
/// that the drain cancelled.
pub async fn Server::stop(
  self : Server,
  drain_limit~ : @signalr.TimeLimit = @signalr.TimeLimit::seconds(5) catch {
    _ => panic()
  },
) -> DrainReport {
  self.stopping.val = true
  let at = @async.now() + drain_limit.to_milliseconds()
  let open = self.sessions.length()
  // Drop the ends of sessions that ended before the stop.
  while (self.ends.try_get() catch { _ => None }) is Some(_) {

  }
  for _, events in self.sessions {
    events.put(Drain(at)) catch {
      _ => ()
    }
  }
  let mut cancelled = 0
  for _ in 0..<open {
    let end = self.ends.get() catch { _ => break }
    cancelled += end.cancelled
  }
  self.http.close()
  { connections: open, cancelled, }
}
