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
async fn respond(
  conn : @http.ServerConnection,
  code : Int32,
  reason : String,
  body? : String,
) -> Unit {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  let bytes = @utf8.encode(body.unwrap_or(""))
  if body is Some(_) {
    headers[@http.CaseInsensitiveString("Content-Type")] = "application/json"
  }
  headers[@http.CaseInsensitiveString("Content-Length")] = bytes
    .length()
    .to_string()
  conn.send_response(code, reason, extra_headers=headers)
  conn.write(bytes) catch {
    _ => ()
  }
  conn.end_response()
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
  match route(self.options.endpoint, request.meth, request.path) {
    NotFound => {
      conn.skip_request_body()
      respond(conn, 404, "Not Found")
    }
    MethodNotAllowed => {
      conn.skip_request_body()
      respond(conn, 405, "Method Not Allowed")
    }
    Negotiate(version) => {
      conn.skip_request_body()
      if self.stopping.val {
        return respond(conn, 503, "Service Unavailable")
      }
      let connection = self.entropy.connection(version)
      let now = @async.now()
      self.negotiations.val = self.negotiations.val
        .expire(now)
        .add(connection, now)
      let response : @signalr.NegotiateResponse = Connection(connection)
      respond(conn, 200, "OK", body=response.to_json_text())
    }
    Connect(id) => {
      let upgrade = header(request, "Upgrade").map(text => text.to_lower())
      guard upgrade == Some("websocket") else {
        conn.skip_request_body()
        return respond(conn, 400, "Bad Request")
      }
      if self.stopping.val {
        return respond(conn, 503, "Service Unavailable")
      }
      let connection_id = match id {
        None => {
          // A client that skips negotiation.
          let text = self.entropy.identifier()
          @signalr.ConnectionId::parse(text) catch {
            _ => raise NoEntropy
          }
        }
        Some(key) => {
          let (next, lookup) = self.negotiations.val.attach(key, @async.now())
          self.negotiations.val = next
          match lookup {
            Found(connection) => connection.connection_id
            NotFound => return respond(conn, 404, "Not Found")
            InUse => return respond(conn, 409, "Conflict")
          }
        }
      }
      let ws = @websocket.Conn::from_http_server(request, conn)
      let number = self.next_session.val
      self.next_session.val += 1
      let connection = Connection::new(
        connection_id,
        self.options.outgoing_messages,
      )
      self.sessions[number] = connection.events
      let end = Ref({ cancelled: 0, })
      defer {
        self.sessions.remove(number)
        if id is Some(key) {
          self.negotiations.val = self.negotiations.val.remove(key)
        }
        put_now(self.ends, end.val)
      }
      end.val = run_session(ws, connection, self.options, self.service)
    }
  }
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
