///|
/// The counts of a session at its end.
priv struct SessionEnd {
  cancelled : Int32
}

///|
/// The error text of a call with one result that was cancelled.
let cancelled_text : String = "Invocation canceled by the client."

///|
/// The parts of WebSocket messages that the session reads before it handles them.
/// An upload item holds its part until the handler takes it.
let inbound_limit : Int32 = 64

///|
/// The calls of one connection that can wait for their turn. When more wait, the
/// session reads no new message until a call starts.
let waiting_limit : Int32 = 1024

///|
/// The stream items that can wait for the WebSocket. A stream handler waits for
/// room, so a stream never fills the queue of outgoing messages.
let stream_item_limit : Int32 = 32

///|
/// The upload streams of one connection that the client can leave open.
let upload_limit : Int32 = 1024

///|
/// The time that the last messages of a connection have to reach the client.
let flush_milliseconds : Int64 = 1000L

///|
/// The time that a disconnect handler has.
let disconnect_milliseconds : Int64 = 5000L

///|
/// The time after the drain limit that the session has to end by itself. Then a
/// session that a client blocks is ended.
let drain_grace_milliseconds : Int64 = 250L

///|
/// A text that waits for the WebSocket.
priv struct Outbound {
  text : String
  kind : OutboundKind
}

///|
priv enum OutboundKind {
  /// A reply, a Ping or a Close.
  Reply
  /// A call from the hub to the client. It counts against the limit of
  /// `Connection::send`.
  HubSend
  /// A stream item. Its handler waits for room.
  StreamItem
}

///|
/// A hub method that runs.
priv struct Running {
  id : @signalr.InvocationId?
  kind : @signalr.CallKind
  uploads : ReadOnlyArray[@signalr.StreamId]
  task : @async.Task[Unit]
}

///|
/// The state of one WebSocket connection. One loop handles every event of the
/// connection, so the protocol state needs no lock and the calls keep their
/// order (design HUB-1).
priv struct Session {
  ws : @websocket.Conn
  options : ServerOptions
  service : HubService
  connection : Connection
  group : @async.TaskGroup
  outbox : @aqueue.Queue[Outbound]
  inbound_room : @async.Semaphore
  stream_room : @async.Semaphore
  mut state : @signalr.ProtocolState
  mut timers : @signalr.KeepAlive
  /// The calls that arrived and wait for their turn, in order.
  waiting : Array[@signalr.Call]
  running : Map[Int32, Running]
  /// The calls to the client that wait for a result.
  client_calls : Map[@signalr.InvocationId, @aqueue.Queue[ClientReply]]
  mut next_ticket : Int32
  /// The connect handler completed, so calls can start.
  mut ready : Bool
  /// The places of `inbound_room` that the session holds while too many calls
  /// wait.
  mut held : Int32
  /// The session reads no message, because it has not handled the last ones.
  mut paused : Bool
  /// The session is at its end, and reads only to get the Close of the client.
  mut discarding : Bool
  /// The reader is inside a WebSocket message.
  mut in_message : Bool
  /// Gets a value when the reader is at the end of a message.
  message_end : @aqueue.Queue[Unit]
  /// The time since the writer takes no text.
  mut blocked_since : Int64?
  mut cause : @signalr.DisconnectCause?
  mut cancelled : Int32
}

///|
/// The number of bytes at the start of `bytes` that end between two characters. At
/// most 3 bytes of an incomplete UTF-8 character stay.
fn complete_length(bytes : BytesView) -> Int32 {
  let length = bytes.length()
  for back in 1..<=3 {
    guard back <= length else { break }
    let byte = bytes[length - back].to_int()
    // A continuation byte is 10xxxxxx; look for the first byte of the character.
    guard byte >= 0x80 else { break }
    guard byte >= 0xC0 else { continue }
    let size = if byte >= 0xF0 { 4 } else if byte >= 0xE0 { 3 } else { 2 }
    return if back < size { length - back } else { length }
  }
  length
}

///|
/// Keep the first cause of the end of the connection.
fn Session::set_cause(self : Session, cause : @signalr.DisconnectCause) -> Unit {
  if self.cause is None {
    self.cause = Some(cause)
  }
}

///|
/// Put a text into the queue of the writer, and wait when the queue is full. The
/// watcher ends a connection whose client reads nothing for the client timeout.
async fn Session::write(
  self : Session,
  text : String,
  kind : OutboundKind,
) -> Unit {
  let item = { text, kind, }
  guard !self.outbox.try_put(item) else { return }
  self.blocked_since = Some(self.options.clock.now())
  self.outbox.put(item)
  self.blocked_since = None
}

///|
/// Write the `Send` texts of `outputs`.
async fn Session::send(
  self : Session,
  outputs : Array[@signalr.Output],
  kind~ : OutboundKind = Reply,
) -> Unit {
  for output in outputs {
    if output is Send(text) {
      self.write(text, kind)
    }
  }
}

///|
/// Send the Completion of a call. A call that is already completed or a closed
/// connection gives no output.
async fn Session::complete(
  self : Session,
  id : @signalr.InvocationId?,
  outcome : @signalr.Outcome,
) -> Unit {
  guard id is Some(id) else { return }
  let (state, outputs) = self.state.complete(id, outcome) catch { _ => return }
  self.state = state
  self.send(outputs)
}

///|
/// Send a Close message and end the session.
async fn Session::close(
  self : Session,
  cause : @signalr.DisconnectCause,
  error? : String,
  allow_reconnect~ : Bool = false,
) -> Unit {
  self.set_cause(cause)
  let (state, outputs) = self.state.close(error?, allow_reconnect~)
  self.state = state
  self.send(outputs)
}

///|
/// The number of running calls that hold a place of the parallel limit. A
/// stream frees its place when it starts, as in ASP.NET Core.
fn Session::active(self : Session) -> Int32 {
  let mut count = 0
  for _, call in self.running {
    if call.kind == Single {
      count += 1
    }
  }
  count
}

///|
/// Start the waiting calls that the parallel limit permits, in order.
fn Session::start_calls(self : Session) -> Unit {
  while self.ready &&
        self.waiting.length() > 0 &&
        self.active() < self.options.parallel_calls.to_int() {
    self.start_call(self.waiting.remove(0))
  }
  if self.waiting.length() < waiting_limit {
    for _ in 0..<self.held {
      self.inbound_room.release()
    }
    self.held = 0
  }
}

///|
fn Session::start_call(self : Session, call : @signalr.Call) -> Unit {
  let ticket = self.next_ticket
  self.next_ticket += 1
  let events = self.connection.events
  let detailed = self.options.detailed_errors
  let task = self.group.spawn(allow_failure=true, () => {
    let outcome : @signalr.Outcome = try {
      match (call.kind, call.invocation_id) {
        (Stream, Some(id)) => {
          (self.service.stream)(self.connection, call, item => {
            self.stream_room.acquire()
            put_now(events, Item(id, item))
          })
          NoResult
        }
        _ =>
          match (self.service.invoke)(self.connection, call) {
            Some(value) => Result(value)
            None => NoResult
          }
      }
    } catch {
      error => Error(error_text(error, call.target, detailed))
    }
    put_now(events, Finished(ticket, outcome))
  })
  self.running[ticket] = {
    id: call.invocation_id,
    kind: call.kind,
    uploads: call.stream_ids,
    task,
  }
}

///|
/// Forget the upload streams of a call that ended, and the items that no handler
/// takes. Later items of these streams are ignored.
fn Session::drop_uploads(
  self : Session,
  ids : ReadOnlyArray[@signalr.StreamId],
) -> Unit {
  for id in ids {
    if self.connection.uploads.get(id) is Some(queue) {
      self.connection.uploads.remove(id)
      while (queue.try_get() catch { _ => None }) is Some(event) {
        if event is Item(_, release) {
          release()
        }
      }
    }
  }
}

///|
/// The last step of a drain: close when no call waits or runs. The Close message
/// permits a reconnect, so a client with automatic reconnect comes back after a
/// restart of the server, as with ASP.NET Core (design SRV-4).
async fn Session::close_when_idle(self : Session) -> Unit {
  if self.connection.drain_at.val is Some(_) &&
    self.waiting.is_empty() &&
    self.running.is_empty() {
    self.close(ServerStopped, allow_reconnect=true)
  }
}

///|
/// Handle a call from the client: refuse it, or put it behind the waiting calls.
async fn Session::accept(self : Session, call : @signalr.Call) -> Unit {
  let refusal = if self.connection.drain_at.val is Some(_) {
    Some("The server is shutting down.")
  } else {
    match self.service.contract().check_call(call) {
      Ok(_) => None
      Err(text) => Some(text)
    }
  }
  if refusal is Some(text) {
    self.complete(call.invocation_id, Error(text))
    return
  }
  if self.state.open_upload_count() > upload_limit {
    self.close(
      ProtocolViolation("too many open upload streams"),
      error="The connection has too many open upload streams.",
    )
    return
  }
  for stream_id in call.stream_ids {
    self.connection.uploads[stream_id] = @aqueue.Queue(kind=Unbounded)
  }
  self.waiting.push(call)
  self.start_calls()
}

///|
/// Cancel a call that waits or runs. A stream then completes with no error, as
/// in ASP.NET Core; a call with one result completes with an error.
async fn Session::cancel(self : Session, id : @signalr.InvocationId) -> Unit {
  if self.waiting.search_by(call => call.invocation_id == Some(id)) is Some(at) {
    let call = self.waiting.remove(at)
    self.drop_uploads(call.stream_ids)
    self.complete(Some(id), cancel_outcome(call.kind))
    self.start_calls()
    return
  }
  for ticket, call in self.running {
    if call.id == Some(id) {
      call.task.cancel()
      self.running.remove(ticket)
      self.drop_uploads(call.uploads)
      self.complete(Some(id), cancel_outcome(call.kind))
      self.start_calls()
      self.close_when_idle()
      return
    }
  }
}

///|
fn cancel_outcome(kind : @signalr.CallKind) -> @signalr.Outcome {
  match kind {
    Stream => NoResult
    Single => Error(cancelled_text)
  }
}

///|
/// Handle a part of the text of the client. The result tells if upload items of
/// this part wait for their handler; the last one then gives the place back.
async fn Session::receive(self : Session, text : String) -> Bool {
  let now = self.options.clock.now()
  let waiting_items = Ref(0)
  let release = () => {
    waiting_items.val -= 1
    if waiting_items.val == 0 {
      self.inbound_room.release()
    }
  }
  self.timers = self.timers.received(now)
  let (state, outputs) = self.state.receive(text)
  self.state = state
  for output in outputs {
    match output {
      Send(text) => self.write(text, Reply)
      HandshakeCompleted => {
        self.timers = self.timers.handshake_completed(now)
        // The connect handler is a task, so it can call the client and the
        // keep-alive goes on. The calls wait for it.
        self.group.spawn_bg(allow_failure=true, () => {
          let error = try {
            (self.service.connected)(self.connection)
            // The loop can already be at its end, so it must not set this.
            self.connection.accepted.val = true
            None
          } catch {
            @signalr.HubError(text) => Some(text)
            _ => Some("The server refused the connection.")
          }
          put_now(self.connection.events, Connected(error))
        })
      }
      Dispatch(call) => self.accept(call)
      UploadItem(id, item) =>
        if self.connection.uploads.get(id) is Some(queue) {
          waiting_items.val += 1
          put_now(queue, Item(item, release))
        }
      UploadEnded(id, error) =>
        if self.connection.uploads.get(id) is Some(queue) {
          put_now(queue, Ended(error))
        }
      CancelRequested(id) => self.cancel(id)
      Completed(id, outcome) =>
        if self.client_calls.get(id) is Some(reply) {
          self.client_calls.remove(id)
          self.connection.outgoing.val -= 1
          put_now(reply, Done(outcome))
        }
      CloseReceived(close) => self.set_cause(ClientClosed(close.error))
      Violation(error) => self.set_cause(ProtocolViolation(error.message()))
      ItemReceived(_) | HandshakeFailed(_) | Closed => ()
    }
  }
  waiting_items.val > 0
}

///|
/// Start a call from the hub to the client.
async fn Session::call_client(
  self : Session,
  mode : @signalr.CallMode,
  target : @signalr.MethodName,
  arguments : Array[@signalr.HubValue],
  reply : @aqueue.Queue[ClientReply]?,
) -> Unit {
  let (state, invoked, outputs) = self.state.call(mode, target, arguments) catch {
    _ => {
      if reply is Some(queue) {
        put_now(queue, Lost)
      }
      return
    }
  }
  self.state = state
  if (invoked.invocation_id, reply) is (Some(id), Some(queue)) {
    self.client_calls[id] = queue
  }
  // A call with a result keeps its place until the reply.
  self.send(outputs, kind=if reply is None { HubSend } else { Reply })
}

///|
/// Cancel the calls that wait and run, and count them.
fn Session::cancel_all(self : Session) -> Unit {
  self.cancelled += self.running.length() + self.waiting.length()
  for _, call in self.running {
    call.task.cancel()
  }
  self.running.clear()
  self.waiting.clear()
}

///|
async fn Session::tick(self : Session) -> Unit {
  let now = self.options.clock.now()
  if self.connection.drain_at.val is Some(limit) && now >= limit {
    self.cancel_all()
    self.close(ServerStopped, allow_reconnect=true)
    return
  }
  match self.timers.action(now) {
    WaitUntil(_) => ()
    SendPing => {
      let (state, outputs) = self.state.ping() catch { _ => return }
      self.state = state
      self.timers = self.timers.sent(now)
      self.send(outputs)
    }
    TimedOut =>
      if self.paused {
        // The messages of the client wait because the hub is busy.
        self.timers = self.timers.received(now)
      } else {
        self.close(
          TimedOut,
          error="Client timeout elapsed without receiving a message from the client.",
          allow_reconnect=true,
        )
      }
    HandshakeTimedOut => self.close(HandshakeTimedOut)
  }
}

///|
/// Put a tick into the event queue at the next deadline, and end a session that its
/// client blocks. It is not a part of the loop, so it also works while the loop
/// waits for the WebSocket.
async fn Session::watch(self : Session) -> Unit {
  let clock = self.options.clock
  for ;; {
    let now = clock.now()
    let mut next = now + 250L
    if self.timers.action(now) is WaitUntil(at) && at < next {
      next = at
    }
    if self.connection.drain_at.val is Some(limit) {
      if now >= limit + drain_grace_milliseconds {
        self.cancel_all()
        (self.connection.abort.val)(ServerStopped)
        return
      }
      if limit > now && limit < next {
        next = limit
      }
    }
    if self.blocked_since is Some(since) &&
      now >= since + self.options.client_timeout.to_milliseconds() {
      (self.connection.abort.val)(SlowClient)
      return
    }
    clock.sleep_until(if next <= now { now + 5L } else { next })
    put_now(self.connection.events, Tick)
  }
}

///|
/// Handle the events of the connection, one at a time, until it is closed.
async fn Session::run(self : Session) -> Unit {
  while !self.state.is_closed() {
    match self.connection.events.get() {
      Text(text) => {
        let held = self.receive(text)
        if held {
          // The upload items give the place back.
        } else if self.waiting.length() >= waiting_limit {
          self.held += 1
        } else {
          self.inbound_room.release()
        }
      }
      Connected(None) => {
        self.ready = true
        self.start_calls()
      }
      Connected(Some(error)) => self.close(ClosedByServer, error~)
      Finished(ticket, outcome) =>
        // A cancelled call is not in the map, and it has its Completion.
        if self.running.get(ticket) is Some(call) {
          self.running.remove(ticket)
          self.drop_uploads(call.uploads)
          self.complete(call.id, outcome)
          self.start_calls()
          self.close_when_idle()
        }
      Item(id, item) => {
        let (state, outputs) = self.state.send_item(id, item) catch {
          _ => (self.state, [])
        }
        self.state = state
        if outputs.is_empty() {
          // The client cancelled the stream, so the item is dropped.
          self.stream_room.release()
        } else {
          self.send(outputs, kind=StreamItem)
        }
      }
      Outgoing(target, arguments) =>
        self.call_client(NonBlocking, target, arguments, None)
      ClientCall(target, arguments, reply) =>
        self.call_client(Blocking, target, arguments, Some(reply))
      CloseRequested(error, allow_reconnect) =>
        self.close(ClosedByServer, error?, allow_reconnect~)
      TransportEnded(text) => {
        self.set_cause(TransportError(text))
        return
      }
      Drain => self.close_when_idle()
      Tick => self.tick()
    }
  }
}

///|
/// Write the queued texts to the WebSocket until the queue is closed and empty.
async fn Session::write_loop(self : Session) -> Unit {
  for ;; {
    let item = self.outbox.get() catch { _ => return }
    self.ws.send_text(item.text) catch {
      error => {
        put_now(self.connection.events, TransportEnded(error.to_string()))
        return
      }
    }
    self.timers = self.timers.sent(self.options.clock.now())
    match item.kind {
      Reply => ()
      HubSend => self.connection.outgoing.val -= 1
      StreamItem => self.stream_room.release()
    }
  }
}

///|
/// Put each part of the WebSocket messages into the event queue. The session gives
/// a place back when it has handled a part, so a client that sends faster than the
/// hub works is read more slowly. The size limit is for each hub message, and the
/// protocol state applies it, so one WebSocket message can hold many hub messages.
async fn Session::read_loop(self : Session) -> Unit {
  let events = self.connection.events
  try {
    for ;; {
      let message = self.ws.recv()
      self.in_message = true
      let mut rest = b""
      while message.read() is Some(chunk) {
        let bytes = rest + chunk
        let length = complete_length(bytes)
        rest = bytes[length:].to_owned()
        guard length > 0 else { continue }
        let text = @utf8.decode(bytes[:length])
        if self.discarding {
          continue
        }
        if !self.inbound_room.try_acquire() {
          self.paused = true
          self.inbound_room.acquire()
          self.paused = false
          self.timers = self.timers.received(self.options.clock.now())
        }
        put_now(events, Text(text))
      }
      guard rest.is_empty() || self.discarding else {
        fail("the message is not valid UTF-8")
      }
      self.in_message = false
      put_now(self.message_end, ())
    }
  } catch {
    error => {
      self.in_message = false
      put_now(self.message_end, ())
      put_now(events, TransportEnded(error.to_string()))
    }
  }
}

///|
/// Run one WebSocket connection until it ends. The last action puts the number of
/// cancelled calls into `done`.
async fn run_session(
  ws : @websocket.Conn,
  connection : Connection,
  options : ServerOptions,
  service : HubService,
) -> Unit {
  let clock = options.clock
  let end = Ref({ cancelled: 0, })
  let cause : Ref[@signalr.DisconnectCause] = Ref(
    TransportError("the server ended"),
  )
  defer put_now(connection.done, end.val)
  defer ws.close()
  defer connection.end_events()
  defer @async.protect_from_cancel(() => {
    if connection.accepted.val {
      ignore(
        @timing.within(clock, disconnect_milliseconds, () => {
          (service.disconnected)(connection, cause.val)
        }) catch {
          _ => None
        },
      )
    }
  })
  @async.with_task_group(group => {
    let session : Session = {
      ws,
      options,
      service,
      connection,
      group,
      outbox: @aqueue.Queue(
        kind=Blocking(options.outgoing_messages.to_int() + stream_item_limit),
      ),
      inbound_room: @async.Semaphore(inbound_limit),
      stream_room: @async.Semaphore(stream_item_limit),
      state: @signalr.ProtocolState::server(
        max_message_size=options.max_message_size,
        max_message_depth=options.max_message_depth,
      ),
      timers: @signalr.KeepAlive::new(
        clock.now(),
        interval=options.keep_alive,
        timeout=options.client_timeout,
        handshake_timeout=options.handshake_timeout,
      ),
      waiting: [],
      running: Map([]),
      client_calls: Map([]),
      next_ticket: 0,
      ready: false,
      held: 0,
      paused: false,
      discarding: false,
      in_message: false,
      message_end: @aqueue.Queue(kind=Unbounded),
      blocked_since: None,
      cause: None,
      cancelled: 0,
    }
    let writer = group.spawn(no_wait=true, () => session.write_loop())
    let reader = group.spawn(no_wait=true, () => session.read_loop())
    let main = group.spawn(no_wait=true, allow_failure=true, () => session.run())
    let aborted = Ref(false)
    connection.abort.val = why => {
      session.set_cause(why)
      aborted.val = true
      main.cancel()
    }
    group.spawn_bg(no_wait=true, () => session.watch())
    main.wait() catch {
      _ => ()
    }
    connection.abort.val = _ => ()
    for _, call in session.running {
      call.task.cancel()
    }
    for _, reply in session.client_calls {
      put_now(reply, Lost)
    }
    // The session handles no more events, and the disconnect handler can call the
    // client too.
    connection.end_events()
    cause.val = session.cause.unwrap_or(ClosedByServer)
    end.val = { cancelled: session.cancelled, }
    if !aborted.val {
      // Let the writer send the last messages, and then end the WebSocket. The
      // session first reads the message that the client still writes, so that
      // the client gets the Close message and not a broken connection.
      session.outbox.close()
      session.discarding = true
      if session.paused {
        // The reader waits for a place, which no handled message gives now.
        session.inbound_room.release()
      }
      ignore(
        @timing.within(clock, flush_milliseconds, () => {
          writer.wait()
          while session.in_message {
            session.message_end.get()
          }
          ws.send_close()
          reader.wait()
        }) catch {
          _ => None
        },
      )
    }
    group.return_immediately()
  })
}
