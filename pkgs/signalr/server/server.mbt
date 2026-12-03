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
  priv sessions : Map[Int32, Connection]
  priv room : @async.Semaphore
  priv next_session : Ref[Int32]
  priv stopping : Ref[Bool]
  priv listener : Listener
}

///|
/// The end of the accept loop. On Windows, an accept that waits does not wake when
/// another task closes the socket. So `stop` asks `run` to cancel its accept, and
/// the side that uses the socket closes it.
priv struct Listener {
  mut running : Bool
  stop : @aqueue.Queue[Unit]
  closed : @aqueue.Queue[Unit]
}

///|
/// Bind a server for `service` to `address`. For port 0, `Server::address` gives
/// the port that the platform chose. A bind that the platform or a Moonrun policy
/// refuses raises `BindFailed` with the address. A source with no random bytes
/// raises `NoEntropy`.
pub async fn Server::bind(
  address : BindAddress,
  options : ServerOptions,
  service : HubService,
  entropy~ : Entropy = Entropy::platform(),
) -> Server raise ServerError {
  ignore(entropy.identifier())
  let http = @http.Server(address.addr, reuse_addr=true) catch {
    error =>
      raise BindFailed(address=address.to_string(), detail=error.to_string())
  }
  {
    options,
    service,
    entropy,
    http,
    negotiations: Ref(Negotiations::new(options.negotiate_timeout)),
    sessions: Map([]),
    room: @async.Semaphore(options.max_connections.to_int()),
    next_session: Ref(0),
    stopping: Ref(false),
    listener: {
      running: false,
      stop: @aqueue.Queue(kind=Unbounded),
      closed: @aqueue.Queue(kind=Unbounded),
    },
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
/// The part of a body that a client must take in one handshake timeout.
let body_part : Int32 = 65536

///|
/// Skip the request body, send a reply, and tell the program. A client that does
/// not send its request body, or does not take the next part of the reply, in the
/// handshake timeout loses the connection.
async fn Server::send(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
  status : Int32,
  reason : String,
  headers : @http.Headers,
  body : Bytes,
) -> AfterRequest {
  let limit = self.options.handshake_timeout.to_milliseconds()
  let in_time = async fn(step : async () -> Unit) -> Bool {
    @timing.within(self.options.clock, limit, step) is Some(_)
  }
  guard in_time(() => conn.skip_request_body()) else { return Ended }
  let headers = headers.copy()
  // HTTP permits no Content-Length with 204, and a 304 has the length of another
  // reply.
  if !(status is (204 | 304)) {
    headers["Content-Length"] = body.length().to_string()
  }
  self.replied(request, status)
  guard in_time(() => conn.send_response(status, reason, extra_headers=headers)) else {
    return Ended
  }
  if !(request.meth is Head) {
    for rest = body[:]; !rest.is_empty(); {
      let length = if rest.length() > body_part {
        body_part
      } else {
        rest.length()
      }
      guard in_time(() => conn.write(rest[:length])) else { return Ended }
      continue rest[length:]
    }
  }
  guard in_time(() => conn.end_response()) else { return Ended }
  KeepOpen
}

///|
/// Send a reply of the server itself.
async fn Server::respond(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
  code : Int32,
  reason : String,
  body? : String,
) -> AfterRequest {
  let headers : @http.Headers = Map([])
  if body is Some(_) {
    headers["Content-Type"] = "application/json"
  }
  self.send(
    request,
    conn,
    code,
    reason,
    headers,
    @utf8.encode(body.unwrap_or("")),
  )
}

///|
/// Tell the program why the server refused a request. The reason comes from the
/// program and can hold a secret of the request.
fn Server::refused(
  self : Server,
  request : @http.RequestHeader,
  reason : String,
) -> Unit {
  let query = split_target(request.path).1
  let secrets = [
      bearer_text(request),
      query.get("access_token"),
      query.get("id"),
    ]
    .filter_map(secret => secret)
    .filter(secret => !secret.is_empty())
  // The longest first, because one can be a part of another.
  secrets.sort_by((a, b) => b.length().compare(a.length()))
  let reason = secrets
    .iter()
    .fold(init=reason, (text, secret) => {
      text.replace_all(old=secret, new="[REDACTED]")
    })
  (self.options.on_event)(
    Refused(target=@signalr.redact_target(request.path), reason~),
  )
}

///|
/// The result of the authentication of a request.
priv enum Access {
  Granted(@signalr.Identity)
  Denied(code~ : Int32, reason~ : String)
}

///|
/// The token text of the bearer header.
fn bearer_text(request : @http.RequestHeader) -> String? {
  guard header(request, "Authorization") is Some(value) else { return None }
  let value = value.trim(chars=" ").to_owned()
  guard value.length() > 7 && value[:7].to_owned().to_lower() == "bearer " else {
    return None
  }
  Some(value[7:].trim(chars=" ").to_owned())
}

///|
/// The access token text of a request: the bearer header, or the
/// `access_token` query value when the request has no bearer header.
fn token_text(request : @http.RequestHeader) -> String? {
  match bearer_text(request) {
    Some(text) => Some(text)
    None => split_target(request.path).1.get("access_token")
  }
}

///|
/// Authenticate a request and apply the policy for every connection.
async fn Server::access(self : Server, request : @http.RequestHeader) -> Access {
  let identity = match self.options.authenticate {
    None => @signalr.Identity::anonymous()
    Some(authenticate) => {
      let text = token_text(request)
      let refuse = (reason : String) => {
        self.refused(request, reason)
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
/// The time between two tries after a failed accept.
let accept_retry_milliseconds : Int64 = 100L

///|
/// The time with no new connection after which the server gives up.
let accept_limit_milliseconds : Int64 = 60000L

///|
/// Serve requests until `stop` ends the server. A failed accept, for example
/// because the process has no free file descriptor, goes to the listener of the
/// options, and the server tries again: the open connections stay. When each
/// accept fails for a minute, `run` raises `AcceptFailed`.
pub async fn Server::run(self : Server) -> Unit {
  if self.stopping.val {
    return
  }
  self.listener.running = true
  defer {
    self.http.close()
    self.listener.running = false
    put_now(self.listener.closed, ())
  }
  @async.with_task_group(group => {
    let accepting = group.spawn(no_wait=true, () => self.accept_loop(group))
    self.listener.stop.get()
    accepting.cancel()
    // The socket closes after the accept ended, and not during it.
    accepting.wait() catch {
      _ => ()
    }
    group.return_immediately()
  })
}

///|
async fn Server::accept_loop(self : Server, group : @async.TaskGroup) -> Unit {
  let clock = self.options.clock
  let mut failing_since : Int64? = None
  for ;; {
    self.room.acquire()
    let conn = self.http.accept() catch {
      error => {
        self.room.release()
        if @async.is_being_cancelled() {
          raise error
        }
        let now = clock.now()
        let since = failing_since.unwrap_or(now)
        if failing_since is None {
          (self.options.on_event)(AcceptFailed(error.to_string()))
        }
        failing_since = Some(since)
        guard now - since < accept_limit_milliseconds else {
          raise ServerError::AcceptFailed(detail=error.to_string())
        }
        clock.sleep_until(now + accept_retry_milliseconds)
        continue
      }
    }
    failing_since = None
    group.spawn_bg(no_wait=true, allow_failure=true, () => {
      defer self.room.release()
      defer conn.close()
      self.serve_connection(conn)
    })
  }
}

///|
/// Handle the requests of one TCP connection. A client that sends no complete
/// request in the handshake timeout loses the connection.
async fn Server::serve_connection(
  self : Server,
  conn : @http.ServerConnection,
) -> Unit {
  let limit = self.options.handshake_timeout.to_milliseconds()
  for ;; {
    guard @timing.within(self.options.clock, limit, () => conn.read_request())
      is Some(request) else {
      return
    }
    guard self.handle(request, conn) is KeepOpen else { return }
  }
}

///|
/// What follows a request.
priv enum AfterRequest {
  /// The TCP connection can carry one more request.
  KeepOpen
  /// The TCP connection was a WebSocket, which ended, or its client was too slow.
  Ended
}

///|
async fn Server::handle(
  self : Server,
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
) -> AfterRequest {
  let reply = async fn(code : Int32, reason : String) -> AfterRequest {
    self.respond(request, conn, code, reason)
  }
  let seen = HttpRequest::of(request)
  if (self.options.admit)(seen) is Deny(reason) {
    self.refused(request, reason)
    return reply(403, "Forbidden")
  }
  match route(self.options.endpoint, request.meth, request.path) {
    NotFound =>
      match self.options.fallback {
        None => reply(404, "Not Found")
        // A success would open a tunnel, which this server is not.
        Some(_) if request.meth is Connect => reply(405, "Method Not Allowed")
        Some(fallback) => {
          guard !self.stopping.val else {
            return reply(503, "Service Unavailable")
          }
          let answer = fallback(seen) catch {
            error => {
              if @async.is_being_cancelled() {
                raise error
              }
              self.refused(request, "the fallback failed: \{error}")
              return reply(500, "Internal Server Error")
            }
          }
          self.send(
            request,
            conn,
            answer.status,
            reason_phrase(answer.status),
            answer.headers,
            answer.body,
          )
        }
      }
    MethodNotAllowed => reply(405, "Method Not Allowed")
    Negotiate(version) => {
      guard !self.stopping.val else { return reply(503, "Service Unavailable") }
      match self.access(request) {
        Denied(code~, reason~) => reply(code, reason)
        Granted(identity) => {
          let connection = self.entropy.connection(version) catch {
            _ => return reply(500, "Internal Server Error")
          }
          let now = self.options.clock.now()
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
        return reply(400, "Bad Request")
      }
      guard !self.stopping.val else { return reply(503, "Service Unavailable") }
      match id {
        Some(key) => {
          let (next, lookup) = self.negotiations.val.attach(
            key,
            self.options.clock.now(),
          )
          self.negotiations.val = next
          match lookup {
            Found(connection, identity) => {
              defer {
                self.negotiations.val = self.negotiations.val.remove(key)
              }
              self.serve(request, conn, connection.connection_id, identity)
            }
            NotFound => reply(404, "Not Found")
            InUse => reply(409, "Conflict")
          }
        }
        None =>
          // A client that skips negotiation.
          match self.access(request) {
            Denied(code~, reason~) => reply(code, reason)
            Granted(identity) => {
              let connection = self.entropy.connection(Version0) catch {
                _ => return reply(500, "Internal Server Error")
              }
              self.serve(request, conn, connection.connection_id, identity)
            }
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
) -> AfterRequest {
  let ws = @websocket.Conn::from_http_server(request, conn)
  self.replied(request, 101)
  let number = self.next_session.val
  self.next_session.val += 1
  let connection = Connection::new(id, identity, self.options.outgoing_messages)
  if self.stopping.val {
    // The stop began while the WebSocket opened.
    connection.drain_at.val = Some(self.options.clock.now())
    put_now(connection.events, Drain)
  }
  self.sessions[number] = connection
  defer self.sessions.remove(number)
  run_session(ws, connection, self.options, self.service)
  Ended
}

///|
/// Stop the server with a graceful drain: refuse new connections and calls,
/// wait for the open calls until `drain_limit`, then send a Close message to
/// each connection and end it. Gives the number of connections and of the calls
/// that the drain cancelled.
///
/// A client that reads nothing cannot hold the stop: after the limit, a connection
/// ends in about a second. Then its disconnect handler runs, for at most 5 seconds.
pub async fn Server::stop(
  self : Server,
  drain_limit~ : @signalr.TimeLimit = @signalr.TimeLimit::default_drain(),
) -> DrainReport {
  self.stopping.val = true
  let at = self.options.clock.now() + drain_limit.to_milliseconds()
  let open = self.sessions.values().collect()
  for connection in open {
    connection.drain_at.val = Some(at)
    put_now(connection.events, Drain)
  }
  let mut cancelled = 0
  for connection in open {
    let end = connection.done.get()
    put_now(connection.done, end)
    cancelled += end.cancelled
  }
  if self.listener.running {
    put_now(self.listener.stop, ())
    self.listener.closed.get()
    // Another stop can wait for the same end.
    put_now(self.listener.closed, ())
  } else {
    self.http.close()
  }
  { connections: open.length(), cancelled, }
}
