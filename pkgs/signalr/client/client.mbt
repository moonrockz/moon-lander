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
pub impl Show for ClientError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend ClientError with Show::{output, to_string}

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
  priv access_token : (async () -> @signalr.AccessToken?)?
  priv skip_negotiation : Bool
  priv peer : @signalr.PeerProfile
  priv keep_alive : @signalr.TimeLimit
  priv server_timeout : @signalr.TimeLimit
  priv handshake_timeout : @signalr.TimeLimit
  priv max_message_size : @signalr.SizeLimit?
  priv max_message_depth : @signalr.DepthLimit
  priv on_unknown_method : (@signalr.MethodName) -> Unit
  priv on_handler_error : (@signalr.MethodName, Error) -> Unit
  priv on_close : (CloseInfo) -> Unit
  priv clock : @signalr.Clock
}

///|
/// Client options. `access_token` gives the token before each negotiate and
/// each WebSocket start. `peer` decides the cancellation of calls with one
/// result; the default is the safe choice, a .NET 10 server. Each time limit uses
/// `clock`, which a test replaces.
pub fn ClientOptions::new(
  access_token? : async () -> @signalr.AccessToken?,
  skip_negotiation~ : Bool = false,
  peer~ : @signalr.PeerProfile = DotNet10,
  keep_alive~ : @signalr.TimeLimit = @signalr.TimeLimit::default_keep_alive(),
  server_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_client_timeout(),
  handshake_timeout~ : @signalr.TimeLimit = @signalr.TimeLimit::default_handshake_timeout(),
  max_message_size? : @signalr.SizeLimit,
  max_message_depth~ : @signalr.DepthLimit = @signalr.DepthLimit::default_message_depth(),
  on_unknown_method~ : (@signalr.MethodName) -> Unit = _ => (),
  on_handler_error~ : (@signalr.MethodName, Error) -> Unit = (_, _) => (),
  on_close~ : (CloseInfo) -> Unit = _ => (),
  clock~ : @signalr.Clock = @timing.system_clock(),
) -> ClientOptions {
  {
    access_token,
    skip_negotiation,
    peer,
    keep_alive,
    server_timeout,
    handshake_timeout,
    max_message_size,
    max_message_depth,
    on_unknown_method,
    on_handler_error,
    on_close,
    clock,
  }
}

///|
/// The options with one more function that gets the end of the connection. It
/// runs after the functions that the options have.
pub fn ClientOptions::with_on_close(
  self : ClientOptions,
  on_close : (CloseInfo) -> Unit,
) -> ClientOptions {
  let first = self.on_close
  {
    ..self,
    on_close: info => {
      first(info)
      on_close(info)
    },
  }
}

///|
priv enum Reply {
  Item(@signalr.HubValue)
  Done(@signalr.Outcome)
  Lost(CloseInfo)
}

///|
/// A text that waits for the WebSocket.
priv struct Outbound {
  text : String
  /// The text is an upload item, which holds a place of `upload_room`.
  upload : Bool
  /// The number of the `send` that waits until the text is written.
  send : Int32?
}

///|
/// The upload items that can wait for the WebSocket. A producer waits for room.
let upload_item_limit : Int32 = 32

///|
/// A handler of a client method: it decodes the arguments, and gives the result
/// of a method with a result.
priv struct Handler {
  run : async (ReadOnlyArray[@signalr.HubValue]) -> @signalr.HubValue?
}

///|
/// A client connection to a hub. Make one with `connect`; it lives while the
/// body of `connect` runs.
pub struct HubConnection {
  priv state : Ref[@signalr.ProtocolState]
  priv outbox : @aqueue.Queue[Outbound]
  /// The places for upload items that wait for the WebSocket.
  priv upload_room : @async.Semaphore
  priv waiters : Map[@signalr.InvocationId, @aqueue.Queue[Reply]]
  priv handlers : Map[@signalr.MethodName, Handler]
  priv options : ClientOptions
  priv closed : Ref[CloseInfo?]
  /// The calls of `send` that wait until their message is written.
  priv sends : Map[Int32, @aqueue.Queue[Reply]]
  priv next_send : Ref[Int32]
  priv connection_id : @signalr.ConnectionId?
  priv timers : Ref[@signalr.KeepAlive]
}

///|
/// The access token that the program gives now. An error of the program's
/// function ends the start, so a client never connects without its token.
async fn token(options : ClientOptions) -> @signalr.AccessToken? {
  match options.access_token {
    Some(get) => get()
    None => None
  }
}

///|
/// Negotiate at `hub` and follow at most 100 redirects. Gives the hub URL to
/// connect to, the negotiated connection and the access token of the last
/// redirect.
async fn negotiate(
  hub : HubUrl,
  options : ClientOptions,
) -> (HubUrl, @signalr.NegotiatedConnection, @signalr.AccessToken?) {
  let mut url = hub
  let mut redirect_token : @signalr.AccessToken? = None
  for redirects = 0; ; redirects = redirects + 1 {
    guard redirects <= 100 else { raise TooManyRedirects }
    let bearer = match redirect_token {
      Some(token) => Some(token)
      None => token(options)
    }
    let headers : Map[@http.CaseInsensitiveString, String] = Map([])
    if bearer is Some(token) {
      headers[@http.CaseInsensitiveString("Authorization")] = "Bearer \{token.expose()}"
    }
    let (response, body) = @http.request_text(
      Post,
      url.negotiate(),
      "",
      headers~,
    ) catch {
      error => raise NegotiateFailed(hide(error.to_string(), [], bearer))
    }
    guard response.code == 200 else {
      raise NegotiateFailed("HTTP \{response.code} \{response.reason}")
    }
    let text = body.text() catch {
      error => raise NegotiateFailed(error.to_string())
    }
    let parsed = @signalr.NegotiateResponse::parse(
      text,
      max_depth=options.max_message_depth,
    ) catch {
      error => raise NegotiateFailed(error.message())
    }
    match parsed {
      Connection(connection) => return (url, connection, redirect_token)
      Refused(error) => raise NegotiateFailed(error)
      Redirect(url=next, access_token~) => {
        url = HubUrl::parse(next) catch {
          error => raise NegotiateFailed("the server redirects: \{error}")
        }
        redirect_token = access_token
      }
    }
  }
}

///|
/// Send the handshake request and read until the handshake response. Gives the
/// open state and the outputs of hub messages that came with the response.
async fn handshake(
  transport : Transport,
  options : ClientOptions,
) -> (@signalr.ProtocolState, Array[@signalr.Output]) {
  let (state, outputs) = @signalr.ProtocolState::client(
    max_message_size?=options.max_message_size,
    max_message_depth=options.max_message_depth,
  )
  let mut state = state
  for output in outputs {
    if output is Send(text) {
      (transport.send)(text) catch {
        error => raise HandshakeFailed(error.to_string())
      }
    }
  }
  for ;; {
    let text = (transport.receive)() catch {
      error => raise HandshakeFailed(error.to_string())
    }
    guard text is Some(text) else {
      raise HandshakeFailed("The server ended the connection.")
    }
    let (next, outputs) = state.receive(text)
    state = next
    for i, output in outputs {
      match output {
        HandshakeFailed(error) => raise HandshakeFailed(error)
        HandshakeCompleted => return (state, outputs[i + 1:].to_owned())
        Violation(error) => raise HandshakeFailed(error.message())
        _ => ()
      }
    }
  }
}

///|
/// The time that the Close message has to reach the server.
let flush_milliseconds : Int64 = 1000L

///|
/// Start a connection to the hub at `hub`, for example
/// `http://127.0.0.1:5000/chat`, run `body` with it, and stop it. The start
/// negotiates (unless the options skip it), opens the WebSocket and completes
/// the handshake; a failure raises `ClientError` with the failed step. Register
/// the client methods at the start of `body`, before its first wait, so that no
/// call from the server comes before its handler.
pub async fn[X] connect(
  hub : HubUrl,
  body : async (HubConnection) -> X,
  options~ : ClientOptions = ClientOptions::new(),
) -> X {
  let (target, negotiated, redirect_token) = if options.skip_negotiation {
    (hub, None, None)
  } else {
    let (url, connection, redirect_token) = negotiate(hub, options)
    (url, Some(connection), redirect_token)
  }
  let bearer = match redirect_token {
    Some(token) => Some(token)
    None => token(options)
  }
  let in_query = token_in_query()
  let url = target.websocket(
    id?=negotiated.map(connection => connection.transport_id()),
    access_token?=if in_query { bearer } else { None },
  )
  let transport = open_transport(url, if in_query { None } else { bearer }) catch {
    TransportFailed(_) as error => raise error
    // The text of a platform error can hold the URL, and the URL holds secrets.
    error => {
      let secrets = match negotiated {
        Some(connection) => [url, connection.transport_id()]
        None => [url]
      }
      raise TransportFailed(hide(error.to_string(), secrets, bearer))
    }
  }
  defer (transport.close)()
  let clock = options.clock
  let opened = @timing.within(
    clock,
    options.handshake_timeout.to_milliseconds(),
    () => handshake(transport, options),
  )
  guard opened is Some((state, early)) else {
    raise HandshakeFailed("The server sent no handshake response in time.")
  }
  let now = clock.now()
  let connection : HubConnection = {
    state: Ref(state),
    outbox: @aqueue.Queue(kind=Unbounded),
    upload_room: @async.Semaphore(upload_item_limit),
    waiters: Map([]),
    handlers: Map([]),
    options,
    closed: Ref(None),
    sends: Map([]),
    next_send: Ref(0),
    connection_id: negotiated.map(connection => connection.connection_id),
    timers: Ref(
      @signalr.KeepAlive::new(
        now,
        interval=options.keep_alive,
        timeout=options.server_timeout,
      ).handshake_completed(now),
    ),
  }
  let result : Ref[X?] = Ref(None)
  @async.with_task_group(group => {
    let writer = group.spawn(no_wait=true, () => {
      connection.write_loop(transport)
    })
    group.spawn_bg(no_wait=true, () => {
      connection.handle(group, early)
      connection.read_loop(group, transport)
    })
    group.spawn_bg(no_wait=true, () => connection.timer_loop())
    let failure = try {
      result.val = Some(body(connection))
      None
    } catch {
      error => Some(error)
    }
    connection.stop()
    // Let the writer send the last messages and the Close message.
    connection.outbox.close()
    ignore(
      @timing.within(clock, flush_milliseconds, () => writer.wait()) catch {
        _ => None
      },
    )
    if failure is Some(error) {
      raise error
    }
    group.return_immediately()
  })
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
  upload~ : Bool = false,
  send? : Int32,
) -> Unit {
  for output in outputs {
    if output is Send(text) {
      put_now(self.outbox, { text, upload, send, })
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
  for _, waiter in self.sends {
    put_now(waiter, Lost(info))
  }
  self.sends.clear()
  self.outbox.close()
  (self.options.on_close)(info)
}

///|
async fn HubConnection::write_loop(
  self : HubConnection,
  transport : Transport,
) -> Unit {
  while (Some(self.outbox.get()) catch { _ => None }) is Some(item) {
    (transport.send)(item.text) catch {
      error => {
        self.lose({ error: Some(error.to_string()), allow_reconnect: false, })
        return
      }
    }
    if item.upload {
      self.upload_room.release()
    }
    if item.send is Some(number) && self.sends.get(number) is Some(waiter) {
      self.sends.remove(number)
      put_now(waiter, Done(NoResult))
    }
    self.timers.val = self.timers.val.sent(self.options.clock.now())
  }
  // The connection ended and each message is written. End the WebSocket too, so a
  // server that does not answer cannot hold it open.
  (transport.finish)() catch {
    _ => ()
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
    self.timers.val = self.timers.val.received(self.options.clock.now())
    let (next, outputs) = self.state.val.receive(text)
    self.state.val = next
    self.handle(group, outputs)
    if self.closed.val is Some(_) {
      return
    }
  }
}

///|
/// Handle the outputs of one step of the protocol state.
fn HubConnection::handle(
  self : HubConnection,
  group : @async.TaskGroup,
  outputs : Array[@signalr.Output],
) -> Unit {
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
}

///|
/// Send the Completion of a call from the server, when it wants one.
fn HubConnection::complete(
  self : HubConnection,
  id : @signalr.InvocationId?,
  outcome : @signalr.Outcome,
) -> Unit {
  guard id is Some(id) else { return }
  let (next, outputs) = self.state.val.complete(id, outcome) catch {
    // The connection ended.
    _ => return
  }
  self.state.val = next
  self.queue(outputs)
}

///|
/// Run the handler of a call from the server. A method with no handler is
/// reported and ignored; the connection stays open. The server gets the text of
/// a `HubError` only, so another error shows nothing of the program.
fn HubConnection::dispatch(
  self : HubConnection,
  group : @async.TaskGroup,
  call : @signalr.Call,
) -> Unit {
  guard self.handlers.get(call.target) is Some(handler) else {
    (self.options.on_unknown_method)(call.target)
    self.complete(call.invocation_id, Error("Client didn't provide a result."))
    return
  }
  group.spawn_bg(allow_failure=true, () => {
    let outcome : @signalr.Outcome = try {
      match (handler.run)(call.arguments) {
        Some(value) => Result(value)
        None => NoResult
      }
    } catch {
      error => {
        (self.options.on_handler_error)(call.target, error)
        match error {
          @signalr.HubError(text) => Error(text)
          _ => Error("The client handler of '\{call.target}' failed.")
        }
      }
    }
    self.complete(call.invocation_id, outcome)
  })
}

///|
async fn HubConnection::timer_loop(self : HubConnection) -> Unit {
  let clock = self.options.clock
  while self.closed.val is None {
    let now = clock.now()
    match self.timers.val.action(now) {
      WaitUntil(at) =>
        // A message from the server moves the time, so look again in short steps.
        clock.sleep_until(if at > now + 250L { now + 250L } else { at })
      SendPing => {
        let (next, outputs) = self.state.val.ping() catch {
          _ => (self.state.val, [])
        }
        self.state.val = next
        self.queue(outputs)
        self.timers.val = self.timers.val.sent(now)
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
  uploads : Int32,
) -> (@signalr.Invoked, @aqueue.Queue[Reply]) raise {
  self.check_open()
  let (next, invoked, outputs) = self.state.val.call(
    mode,
    target,
    arguments,
    uploads~,
  )
  self.state.val = next
  let waiter : @aqueue.Queue[Reply] = @aqueue.Queue(kind=Unbounded)
  if invoked.invocation_id is Some(id) {
    self.waiters[id] = waiter
  }
  self.queue(outputs)
  (invoked, waiter)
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
/// A stream of items that the client sends with a call.
pub struct Upload {
  priv produce : async (async (@signalr.HubValue) -> Unit) -> Unit
}

///|
/// An upload stream with items of `item`. `produce` sends each item with its
/// argument, which waits when the server reads slowly. The stream ends when
/// `produce` returns. When `produce` raises, the stream ends with an error, and
/// the server gets only the text of a `HubError`.
pub fn[T] Upload::new(
  item : @signalr.Codec[T],
  produce : async (async (T) -> Unit) -> Unit,
) -> Upload {
  { produce: emit => produce(value => emit(item.encode(value))), }
}

///|
/// Send the items of one upload stream and its end.
async fn HubConnection::send_upload(
  self : HubConnection,
  id : @signalr.StreamId,
  upload : Upload,
) -> Unit {
  let error = try {
    (upload.produce)(value => {
      self.upload_room.acquire()
      let (next, outputs) = self.state.val.upload_item(id, value)
      self.state.val = next
      self.queue(outputs, upload=true)
    })
    None
  } catch {
    @signalr.HubError(text) => Some(text)
    _ => Some("The client did not complete the stream.")
  }
  let (next, outputs) = self.state.val.end_upload(id, error?) catch {
    // The connection ended.
    _ => return
  }
  self.state.val = next
  self.queue(outputs)
}

///|
/// Invoke `method_` with `arguments` and wait for its result. A Completion
/// error raises `HubError` with the text of the server. `uploads` are the
/// streams that the client sends with the call, in the order of the stream
/// parameters of the hub method. A cancelled calling task stops the wait and the
/// uploads.
pub async fn[A, R] HubConnection::invoke(
  self : HubConnection,
  method_ : @signalr.HubMethod[A, R],
  arguments : A,
  uploads~ : Array[Upload] = [],
) -> R {
  let values = method_.arguments().encode(arguments)
  let (invoked, waiter) = self.start_call(
    Blocking,
    method_.name(),
    values,
    uploads.length(),
  )
  let id = invoked.invocation_id.unwrap()
  let finished = Ref(false)
  defer (if !finished.val { self.abandon(id, Single) })
  let reply = if uploads.is_empty() {
    waiter.get()
  } else {
    let reply : Ref[Reply?] = Ref(None)
    @async.with_task_group(group => {
      for i, upload in uploads {
        group.spawn_bg(no_wait=true, () => {
          self.send_upload(invoked.stream_ids[i], upload)
        })
      }
      reply.val = Some(waiter.get())
      group.return_immediately()
    })
    reply.val.unwrap()
  }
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
/// Send `method_` with `arguments` as a non-blocking invocation. The call returns
/// when the message is written to the WebSocket; the server sends no reply. When the
/// connection ends first, it raises `Disconnected`.
pub async fn[A, R] HubConnection::send(
  self : HubConnection,
  method_ : @signalr.HubMethod[A, R],
  arguments : A,
) -> Unit {
  let values = method_.arguments().encode(arguments)
  self.check_open()
  let (next, _, outputs) = self.state.val.call(
    NonBlocking,
    method_.name(),
    values,
  )
  self.state.val = next
  let number = self.next_send.val
  self.next_send.val += 1
  let waiter : @aqueue.Queue[Reply] = @aqueue.Queue(kind=Unbounded)
  self.sends[number] = waiter
  defer self.sends.remove(number)
  self.queue(outputs, send=number)
  if waiter.get() is Lost(info) {
    raise Disconnected(error=info.error, allow_reconnect=info.allow_reconnect)
  }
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
  let (invoked, waiter) = self.start_call(Streaming, method_.name(), values, 0)
  let id = invoked.invocation_id.unwrap()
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
  self.handlers[method_.name()] = {
    run: values => {
      handler(method_.arguments().decode(values))
      None
    },
  }
}

///|
/// Run `handler` for each call of the client method `call` from the server, and
/// send its result. A handler that raises `HubError` sends that text.
pub fn[A, R] HubConnection::on_call(
  self : HubConnection,
  call : @signalr.ClientCall[A, R],
  handler : async (A) -> R,
) -> Unit {
  self.handlers[call.name()] = {
    run: values => {
      Some(call.result().encode(handler(call.arguments().decode(values))))
    },
  }
}

///|
/// Send a Close message and end the connection. Open calls, and sends that wait for
/// the WebSocket, fail with `Disconnected`. The client still tries to write a message
/// that was queued before the stop.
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
  // The writer still tries to send these messages, but a WebSocket that takes no
  // data must not hold their callers.
  for _, waiter in self.sends {
    put_now(waiter, Lost({ error: None, allow_reconnect: false, }))
  }
  self.sends.clear()
  // The writer sends the queued messages and then ends the WebSocket.
  self.outbox.close()
  (self.options.on_close)({ error: None, allow_reconnect: false, })
}

///|
/// Put `value` into `queue` with no wait. A closed queue drops it.
fn[X] put_now(queue : @aqueue.Queue[X], value : X) -> Unit {
  ignore(queue.try_put(value) catch { _ => false })
}

///|
/// `text` with each secret replaced by `[REDACTED]`.
fn hide(
  text : String,
  secrets : Array[String],
  token : @signalr.AccessToken?,
) -> String {
  let mut shown = text
  for secret in secrets {
    shown = shown.replace_all(old=secret, new="[REDACTED]")
  }
  match token {
    Some(token) => shown.replace_all(old=token.expose(), new="[REDACTED]")
    None => shown
  }
}
