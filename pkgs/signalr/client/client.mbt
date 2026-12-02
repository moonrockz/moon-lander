///|
/// A failure of a client connection. Each start failure names its step.
#derive(Debug)
pub suberror ClientError {
  /// The negotiate request failed or the server refused it.
  NegotiateFailed(String)
  /// The server sent more than 100 negotiate redirects.
  TooManyRedirects
  /// The WebSocket did not open.
  TransportFailed(String)
  /// The server refused the handshake, or the handshake failed.
  HandshakeFailed(String)
  /// The connection ended before the call completed. `error` is the error
  /// text of the server's Close message, when it has one.
  Disconnected(error~ : String?, allow_reconnect~ : Bool)
}

///|
pub extend ClientError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn ClientError::message(self : ClientError) -> String {
  match self {
    NegotiateFailed(text) => "Negotiate failed: \{text}"
    TooManyRedirects => "Negotiate failed: more than 100 redirects."
    TransportFailed(text) => "The WebSocket did not open: \{text}"
    HandshakeFailed(text) => "The handshake failed: \{text}"
    Disconnected(error~, ..) =>
      match error {
        Some(text) => "The connection ended: \{text}"
        None => "The connection ended."
      }
  }
}

///|
/// How a connection ended.
#derive(Eq, Debug)
pub(all) struct CloseInfo {
  /// The error text of the server's Close message, or of the client's own
  /// reason, such as a timeout.
  error : String?
  /// True when the server asks the client to connect again.
  allow_reconnect : Bool
}

///|
pub extend CloseInfo with Eq::{equal, not_equal}

///|
pub extend CloseInfo with @debug.Debug::{to_repr}

///|
/// The options of a client connection.
pub struct ClientOptions {
  priv access_token : (async () -> String?)?
  priv skip_negotiation : Bool
  priv peer : @signalr.PeerProfile
  priv keep_alive : @signalr.TimeLimit
  priv server_timeout : @signalr.TimeLimit
  priv on_unknown_method : (@signalr.MethodName) -> Unit
  priv on_close : (CloseInfo) -> Unit
}

///|
/// Client options. `access_token` gives the token before each negotiate and
/// each WebSocket start. `peer` decides the cancellation of calls with one
/// result; the default is the safe choice, a .NET 10 server.
pub fn ClientOptions::new(
  access_token? : async () -> String?,
  skip_negotiation~ : Bool = false,
  peer~ : @signalr.PeerProfile = DotNet10,
  keep_alive~ : @signalr.TimeLimit = @signalr.TimeLimit::default_keep_alive(),
  server_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_client_timeout(),
  on_unknown_method~ : (@signalr.MethodName) -> Unit = _ => (),
  on_close~ : (CloseInfo) -> Unit = _ => (),
) -> ClientOptions {
  {
    access_token,
    skip_negotiation,
    peer,
    keep_alive,
    server_timeout,
    on_unknown_method,
    on_close,
  }
}

///|
priv enum Reply {
  Item(@signalr.HubValue)
  Done(@signalr.Outcome)
  Lost(CloseInfo)
}

///|
/// A client connection to a hub. Make one with `connect`; it lives while the
/// body of `connect` runs.
pub struct HubConnection {
  priv state : Ref[@signalr.ProtocolState]
  priv outbox : @aqueue.Queue[String]
  priv waiters : Map[@signalr.InvocationId, @aqueue.Queue[Reply]]
  priv handlers : Map[
    @signalr.MethodName,
    async (ReadOnlyArray[@signalr.HubValue]) -> Unit,
  ]
  priv options : ClientOptions
  priv closed : Ref[CloseInfo?]
  priv connection_id : @signalr.ConnectionId?
  priv timers : Ref[@signalr.KeepAlive]
}

///|
async fn token(options : ClientOptions) -> String? noraise {
  match options.access_token {
    Some(get) => get() catch { _ => None }
    None => None
  }
}

///|
/// Negotiate at `hub` and follow at most 100 redirects. Gives the hub URL to
/// connect to, the negotiated connection and the access token to use.
async fn negotiate(
  hub : String,
  options : ClientOptions,
) -> (String, @signalr.NegotiatedConnection, String?) raise ClientError {
  let mut url = hub
  let mut redirect_token : String? = None
  for redirects = 0; ; redirects = redirects + 1 {
    guard redirects <= 100 else { raise TooManyRedirects }
    let bearer = match redirect_token {
      Some(text) => Some(text)
      None => token(options)
    }
    let headers : Map[@http.CaseInsensitiveString, String] = Map([])
    if bearer is Some(text) {
      headers[@http.CaseInsensitiveString("Authorization")] = "Bearer \{text}"
    }
    let (response, body) = @http.request_text(
      Post,
      negotiate_url(url),
      "",
      headers~,
    ) catch {
      error => raise NegotiateFailed(error.to_string())
    }
    let text = body.text() catch {
      error => raise NegotiateFailed(error.to_string())
    }
    guard response.code == 200 else {
      raise NegotiateFailed("HTTP \{response.code} \{response.reason}")
    }
    let parsed = @signalr.NegotiateResponse::parse(text) catch {
      error => raise NegotiateFailed(error.message())
    }
    match parsed {
      Connection(connection) => return (url, connection, bearer)
      Refused(error) => raise NegotiateFailed(error)
      Redirect(url=next, access_token~) => {
        url = next
        redirect_token = access_token.map(value => value.expose())
      }
    }
  }
}

///|
/// Start a connection to the hub at `hub`, for example
/// `http://127.0.0.1:5000/chat`, run `body` with it, and stop it. The start
/// negotiates (unless the options skip it), opens the WebSocket and completes
/// the handshake; a failure raises `ClientError` with the failed step.
pub async fn[X] connect(
  hub : String,
  body : async (HubConnection) -> X,
  options~ : ClientOptions = ClientOptions::new(),
) -> X {
  let (target, transport_id, bearer, connection_id) = if options.skip_negotiation {
    (hub, None, token(options), None)
  } else {
    let (url, connection, bearer) = negotiate(hub, options)
    (
      url,
      Some(connection.transport_id()),
      bearer,
      Some(connection.connection_id),
    )
  }
  let ws_token = if token_in_query() { bearer } else { None }
  let url = match (transport_id, ws_token) {
    (Some(id), Some(text)) => websocket_url(target, id~, access_token=text)
    (Some(id), None) => websocket_url(target, id~)
    (None, Some(text)) => websocket_url(target, access_token=text)
    (None, None) => websocket_url(target)
  }
  let header_token = if token_in_query() { None } else { bearer }
  let transport = open_transport(url, header_token) catch {
    error => raise TransportFailed(error.to_string())
  }
  let (state, outputs) = @signalr.ProtocolState::client()
  for output in outputs {
    if output is Send(text) {
      (transport.send)(text) catch {
        error => raise TransportFailed(error.to_string())
      }
    }
  }
  // Read until the handshake response.
  let mut state = state
  while !state.is_open() {
    guard (transport.receive)() is Some(text) else {
      raise HandshakeFailed("The server ended the connection.")
    }
    let (next, outs) = state.receive(text)
    state = next
    for output in outs {
      match output {
        HandshakeFailed(error) => raise HandshakeFailed(error)
        Violation(error) => raise HandshakeFailed(error.message())
        _ => ()
      }
    }
  }
  let connection : HubConnection = {
    state: Ref(state),
    outbox: @aqueue.Queue(kind=Unbounded),
    waiters: Map([]),
    handlers: Map([]),
    options,
    closed: Ref(None),
    connection_id,
    timers: Ref(
      @signalr.KeepAlive::new(
        @async.now(),
        interval=options.keep_alive,
        timeout=options.server_timeout,
      ).handshake_completed(@async.now()),
    ),
  }
  let result : Ref[X?] = Ref(None)
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => connection.write_loop(transport))
    group.spawn_bg(no_wait=true, () => connection.read_loop(group, transport))
    group.spawn_bg(no_wait=true, () => connection.timer_loop())
    result.val = Some(body(connection))
    connection.stop()
    // Let the writer send the Close message.
    @async.sleep(10)
    group.return_immediately()
  })
  (transport.close)()
  result.val.unwrap()
}

///|
/// The connection ID that negotiate gave, or `None` when the client skipped
/// negotiation.
pub fn HubConnection::connection_id(
  self : HubConnection,
) -> @signalr.ConnectionId? {
  self.connection_id
}

///|
/// Queue the `Send` texts of `outputs`.
fn HubConnection::queue(
  self : HubConnection,
  outputs : Array[@signalr.Output],
) -> Unit {
  for output in outputs {
    if output is Send(text) {
      put_now(self.outbox, text)
    }
  }
}

///|
/// End the connection: fail every open call, and tell the program.
fn HubConnection::lose(self : HubConnection, info : CloseInfo) -> Unit {
  guard self.closed.val is None else { return }
  self.closed.val = Some(info)
  for _, waiter in self.waiters {
    put_now(waiter, Lost(info))
  }
  self.waiters.clear()
  self.outbox.close()
  (self.options.on_close)(info)
}

///|
async fn HubConnection::write_loop(
  self : HubConnection,
  transport : Transport,
) -> Unit {
  for ;; {
    let text = self.outbox.get() catch { _ => return }
    (transport.send)(text) catch {
      error => {
        self.lose({ error: Some(error.to_string()), allow_reconnect: false, })
        return
      }
    }
    self.timers.val = self.timers.val.sent(@async.now())
  }
}

///|
async fn HubConnection::read_loop(
  self : HubConnection,
  group : @async.TaskGroup,
  transport : Transport,
) -> Unit {
  for ;; {
    let text = (transport.receive)() catch {
      error => {
        self.lose({ error: Some(error.to_string()), allow_reconnect: false, })
        return
      }
    }
    guard text is Some(text) else {
      self.lose({ error: None, allow_reconnect: false, })
      return
    }
    self.timers.val = self.timers.val.received(@async.now())
    let (next, outputs) = self.state.val.receive(text)
    self.state.val = next
    self.queue(outputs)
    for output in outputs {
      match output {
        ItemReceived(id, item) =>
          if self.waiters.get(id) is Some(waiter) {
            put_now(waiter, Item(item))
          }
        Completed(id, outcome) =>
          if self.waiters.get(id) is Some(waiter) {
            self.waiters.remove(id)
            put_now(waiter, Done(outcome))
          }
        Dispatch(call) => self.dispatch(group, call)
        CloseReceived(close) =>
          self.lose({
            error: close.error,
            allow_reconnect: close.allow_reconnect,
          })
        Violation(error) =>
          self.lose({ error: Some(error.message()), allow_reconnect: false, })
        _ => ()
      }
    }
    if self.closed.val is Some(_) {
      return
    }
  }
}

///|
/// Run the handler of a call from the server. A method with no handler is
/// reported and ignored; the connection stays open.
fn HubConnection::dispatch(
  self : HubConnection,
  group : @async.TaskGroup,
  call : @signalr.Call,
) -> Unit {
  match self.handlers.get(call.target) {
    None => {
      (self.options.on_unknown_method)(call.target)
      if call.invocation_id is Some(id) {
        let (next, outputs) = self.state.val.complete(
          id,
          Error("Client didn't provide a result."),
        ) catch {
          _ => (self.state.val, [])
        }
        self.state.val = next
        self.queue(outputs)
      }
    }
    Some(handler) =>
      group.spawn_bg(allow_failure=true, () => {
        let outcome : @signalr.Outcome = try {
          handler(call.arguments)
          NoResult
        } catch {
          error => Error(error.to_string())
        }
        if call.invocation_id is Some(id) {
          let (next, outputs) = self.state.val.complete(id, outcome) catch {
            _ => (self.state.val, [])
          }
          self.state.val = next
          self.queue(outputs)
        }
      })
  }
}

///|
async fn HubConnection::timer_loop(self : HubConnection) -> Unit {
  for ;; {
    guard self.closed.val is None else { return }
    match self.timers.val.action(@async.now()) {
      WaitUntil(at) => {
        let wait = at - @async.now()
        @async.sleep(
          if wait < 1L {
            1
          } else if wait > 250L {
            250
          } else {
            wait.to_int()
          },
        )
      }
      SendPing => {
        let (next, outputs) = self.state.val.ping() catch {
          _ => (self.state.val, [])
        }
        self.state.val = next
        self.queue(outputs)
        self.timers.val = self.timers.val.sent(@async.now())
      }
      TimedOut | HandshakeTimedOut => {
        let (next, outputs) = self.state.val.close()
        self.state.val = next
        self.queue(outputs)
        self.lose({
          error: Some(
            "Server timeout elapsed without receiving a message from the server.",
          ),
          allow_reconnect: false,
        })
        return
      }
    }
  }
}

///|
/// Raise `Disconnected` when the connection ended.
fn HubConnection::check_open(self : HubConnection) -> Unit raise ClientError {
  if self.closed.val is Some(info) {
    raise Disconnected(error=info.error, allow_reconnect=info.allow_reconnect)
  }
}

///|
/// Start a call and register a waiter for its replies.
fn HubConnection::start_call(
  self : HubConnection,
  mode : @signalr.CallMode,
  target : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
) -> (@signalr.InvocationId?, @aqueue.Queue[Reply]) raise {
  self.check_open()
  let (next, invoked, outputs) = self.state.val.call(mode, target, arguments)
  self.state.val = next
  let waiter : @aqueue.Queue[Reply] = @aqueue.Queue(kind=Unbounded)
  if invoked.invocation_id is Some(id) {
    self.waiters[id] = waiter
  }
  self.queue(outputs)
  (invoked.invocation_id, waiter)
}

///|
/// Stop waiting for a call, and send a CancelInvocation when the server accepts
/// one for a call of `kind` (design WIRE-2). Later replies are ignored.
fn HubConnection::abandon(
  self : HubConnection,
  id : @signalr.InvocationId,
  kind : @signalr.CallKind,
) -> Unit {
  guard self.waiters.contains(id) else { return }
  self.waiters.remove(id)
  if self.options.peer.accepts_cancel(kind) {
    let (next, outputs) = self.state.val.cancel(id) catch {
      _ => (self.state.val, [])
    }
    self.state.val = next
    self.queue(outputs)
  }
}

///|
fn outcome_value(
  outcome : @signalr.Outcome,
) -> @signalr.HubValue raise @signalr.HubError {
  match outcome {
    Result(value) => value
    NoResult => Null
    Error(text) => raise HubError(text)
  }
}

///|
/// Invoke `method_` with `arguments` and wait for its result. A Completion
/// error raises `HubError` with the text of the server. A cancelled calling
/// task stops the wait.
pub async fn[A, R] HubConnection::invoke(
  self : HubConnection,
  method_ : @signalr.HubMethod[A, R],
  arguments : A,
) -> R {
  let values = method_.arguments().encode(arguments)
  let (id, waiter) = self.start_call(Blocking, method_.name(), values)
  let id = id.unwrap()
  let finished = Ref(false)
  defer (if !finished.val { self.abandon(id, Single) })
  let reply = waiter.get()
  finished.val = true
  match reply {
    Done(outcome) =>
      method_
      .result()
      .decode(outcome_value(outcome), path=@signalr.Path::named("result"))
    Lost(info) =>
      raise Disconnected(error=info.error, allow_reconnect=info.allow_reconnect)
    Item(_) =>
      raise @signalr.HubError(
        "The server sent a stream item for an invocation.",
      )
  }
}

///|
/// Send `method_` with `arguments` as a non-blocking invocation. The call
/// returns when the message is queued; the server sends no reply.
pub fn[A, R] HubConnection::send(
  self : HubConnection,
  method_ : @signalr.HubMethod[A, R],
  arguments : A,
) -> Unit raise {
  let values = method_.arguments().encode(arguments)
  ignore(self.start_call(NonBlocking, method_.name(), values))
}

///|
/// Start the stream `method_` with `arguments` and run `on_item` for each item,
/// until the stream ends. A cancelled calling task sends a CancelInvocation and
/// ignores later items.
pub async fn[A, R] HubConnection::stream(
  self : HubConnection,
  method_ : @signalr.HubMethod[A, R],
  arguments : A,
  on_item : async (R) -> Unit,
) -> Unit {
  let values = method_.arguments().encode(arguments)
  let (id, waiter) = self.start_call(Streaming, method_.name(), values)
  let id = id.unwrap()
  let finished = Ref(false)
  defer (if !finished.val { self.abandon(id, Stream) })
  for ;; {
    match waiter.get() {
      Item(value) =>
        on_item(
          method_.result().decode(value, path=@signalr.Path::named("item")),
        )
      Done(outcome) => {
        finished.val = true
        ignore(outcome_value(outcome))
        return
      }
      Lost(info) => {
        finished.val = true
        raise Disconnected(
          error=info.error,
          allow_reconnect=info.allow_reconnect,
        )
      }
    }
  }
}

///|
/// Run `handler` with the decoded arguments for each call of the client method
/// `method_` from the server.
pub fn[A] HubConnection::on(
  self : HubConnection,
  method_ : @signalr.ClientMethod[A],
  handler : async (A) -> Unit,
) -> Unit {
  self.handlers[method_.name()] = values => {
    handler(method_.arguments().decode(values))
  }
}

///|
/// Send a Close message and end the connection. Open calls fail with
/// `Disconnected`.
pub fn HubConnection::stop(self : HubConnection) -> Unit {
  guard self.closed.val is None else { return }
  let (next, outputs) = self.state.val.close()
  self.state.val = next
  self.queue(outputs)
  // Mark the connection closed after the Close message is queued, so the writer
  // still sends it.
  self.closed.val = Some({ error: None, allow_reconnect: false, })
  for _, waiter in self.waiters {
    put_now(waiter, Lost({ error: None, allow_reconnect: false, }))
  }
  self.waiters.clear()
  (self.options.on_close)({ error: None, allow_reconnect: false, })
}

///|
/// Put `value` into `queue` with no wait. A closed queue drops it.
fn[X] put_now(queue : @aqueue.Queue[X], value : X) -> Unit {
  ignore(queue.try_put(value) catch { _ => false })
}
