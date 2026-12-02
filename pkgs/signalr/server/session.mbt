///|
/// The counts of a session at its end.
priv struct SessionEnd {
  cancelled : Int32
}

///|
/// The error text of a call with one result that was cancelled.
let cancelled_text : String = "Invocation canceled by the client."

///|
/// The WebSocket messages that the session reads before it handles them.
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
/// The time that the last messages of a connection have to reach the client.
let flush_milliseconds : Int32 = 1000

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
  mut draining : Int64?
  /// The places of `inbound_room` that the session holds while too many calls
  /// wait.
  mut held : Int32
  mut cause : @signalr.DisconnectCause?
  mut cancelled : Int32
}

///|
/// Read one WebSocket message as text. A message that is far over the limit is
/// cut, so a client cannot make the server hold a very large message; the
/// protocol state then rejects it because of its size.
async fn read_text(
  message : @websocket.Message,
  limit : @signalr.SizeLimit,
) -> String {
  let cap = limit.to_bytes().to_int64() * 4L + 4L
  let buffer = Buffer()
  while message.read() is Some(chunk) {
    buffer.write_bytesview(chunk)
    if buffer.length().to_int64() > cap {
      // With no record separator, the text is one message over the limit.
      return "x".repeat(limit.to_bytes() + 1)
    }
  }
  @utf8.decode(buffer.to_bytes())
}

///|
/// Keep the first cause of the end of the connection.
fn Session::set_cause(self : Session, cause : @signalr.DisconnectCause) -> Unit {
  if self.cause is None {
    self.cause = Some(cause)
  }
}

///|
/// Put a text into the queue of the writer, and wait when the queue is full. A
/// client that reads nothing for the client timeout ends the connection.
async fn Session::write(
  self : Session,
  text : String,
  kind : OutboundKind,
) -> Unit {
  let item = { text, kind, }
  guard !self.outbox.try_put(item) else { return }
  let limit = self.options.client_timeout.to_milliseconds()
  let wait = if limit > 2147483647L { 2147483647 } else { limit.to_int() }
  if @async.with_timeout_opt(wait, () => self.outbox.put(item)) is None {
    (self.connection.abort.val)(SlowClient)
    @async.pause()
  }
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
  self.running[ticket] = { id: call.invocation_id, kind: call.kind, task, }
}

///|
/// The last step of a drain: close when no call waits or runs. The Close message
/// permits a reconnect, so a client with automatic reconnect comes back after a
/// restart of the server, as with ASP.NET Core (design SRV-4).
async fn Session::close_when_idle(self : Session) -> Unit {
  if self.draining is Some(_) &&
    self.waiting.is_empty() &&
    self.running.is_empty() {
    self.close(ServerStopped, allow_reconnect=true)
  }
}

///|
/// Handle a call from the client: refuse it, or put it behind the waiting calls.
async fn Session::accept(self : Session, call : @signalr.Call) -> Unit {
  let refusal = if self.draining is Some(_) {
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
    self.complete(Some(id), cancel_outcome(call.kind))
    self.start_calls()
    return
  }
  for ticket, call in self.running {
    if call.id == Some(id) {
      call.task.cancel()
      self.running.remove(ticket)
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
async fn Session::receive(self : Session, text : String) -> Unit {
  let now = @async.now()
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
          put_now(queue, Item(item))
        }
      UploadEnded(id, error) =>
        if self.connection.uploads.get(id) is Some(queue) {
          put_now(queue, Ended(error))
        }
      CancelRequested(id) => self.cancel(id)
      Completed(id, outcome) =>
        if self.client_calls.get(id) is Some(reply) {
          self.client_calls.remove(id)
          put_now(reply, Done(outcome))
        }
      CloseReceived(close) => self.set_cause(ClientClosed(close.error))
      Violation(error) => self.set_cause(ProtocolViolation(error.message()))
      ItemReceived(_) | HandshakeFailed(_) | Closed => ()
    }
  }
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
  self.send(outputs, kind=HubSend)
}

///|
async fn Session::tick(self : Session) -> Unit {
  let now = @async.now()
  if self.draining is Some(limit) && now >= limit {
    self.cancelled = self.running.length() + self.waiting.length()
    for _, call in self.running {
      call.task.cancel()
    }
    self.running.clear()
    self.waiting.clear()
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
      self.close(
        TimedOut,
        error="Client timeout elapsed without receiving a message from the client.",
        allow_reconnect=true,
      )
    HandshakeTimedOut => self.close(HandshakeTimedOut)
  }
}

///|
/// Handle the events of the connection, one at a time, until it is closed.
async fn Session::run(self : Session) -> Unit {
  while !self.state.is_closed() {
    match self.connection.events.get() {
      Text(text) => {
        self.receive(text)
        if self.waiting.length() >= waiting_limit {
          self.held += 1
        } else {
          self.inbound_room.release()
        }
      }
      Connected(None) => {
        self.ready = true
        self.connection.accepted.val = true
        self.start_calls()
      }
      Connected(Some(error)) => self.close(ClosedByServer, error~)
      Finished(ticket, outcome) =>
        // A cancelled call is not in the map, and it has its Completion.
        if self.running.get(ticket) is Some(call) {
          self.running.remove(ticket)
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
      Drain(limit) => {
        self.draining = Some(limit)
        self.close_when_idle()
      }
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
    self.timers = self.timers.sent(@async.now())
    match item.kind {
      Reply => ()
      HubSend => self.connection.outgoing.val -= 1
      StreamItem => self.stream_room.release()
    }
  }
}

///|
/// Put each WebSocket message into the event queue. The session gives a place
/// back when it has handled a message, so a client that sends faster than the
/// hub works is read more slowly.
async fn Session::read_loop(self : Session) -> Unit {
  let events = self.connection.events
  try {
    for ;; {
      self.inbound_room.acquire()
      let message = self.ws.recv()
      put_now(events, Text(read_text(message, self.options.max_message_size)))
    }
  } catch {
    error => put_now(events, TransportEnded(error.to_string()))
  }
}

///|
/// Run one WebSocket connection until it ends. Gives the number of calls that
/// the drain cancelled.
async fn run_session(
  ws : @websocket.Conn,
  connection : Connection,
  options : ServerOptions,
  service : HubService,
) -> SessionEnd {
  defer ws.close()
  let cause : Ref[@signalr.DisconnectCause] = Ref(TransportError("cancelled"))
  let cancelled = Ref(0)
  // Calls to a client that is gone get no result.
  defer connection.events.close(clear=true)
  let run = async fn() -> Unit {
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
        ),
        timers: @signalr.KeepAlive::new(
          @async.now(),
          interval=options.keep_alive,
          timeout=options.client_timeout,
          handshake_timeout=options.handshake_timeout,
        ),
        waiting: [],
        running: Map([]),
        client_calls: Map([]),
        next_ticket: 0,
        ready: false,
        draining: None,
        held: 0,
        cause: None,
        cancelled: 0,
      }
      let writer = group.spawn(no_wait=true, () => session.write_loop())
      group.spawn_bg(no_wait=true, () => session.read_loop())
      group.spawn_bg(no_wait=true, () => {
        for ;; {
          let wait = match session.timers.action(@async.now()) {
            WaitUntil(at) => at - @async.now()
            _ => 0L
          }
          let wait = match session.draining {
            Some(limit) if limit - @async.now() < wait => limit - @async.now()
            _ => wait
          }
          @async.sleep(
            if wait < 5L {
              5
            } else if wait > 250L {
              250
            } else {
              wait.to_int()
            },
          )
          put_now(connection.events, Tick)
        }
      })
      let main = group.spawn(no_wait=true, allow_failure=true, () => {
        session.run()
      })
      let aborted = Ref(false)
      connection.abort.val = why => {
        session.set_cause(why)
        aborted.val = true
        main.cancel()
      }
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
      cause.val = session.cause.unwrap_or(ClosedByServer)
      cancelled.val = session.cancelled
      if !aborted.val {
        // Let the writer send the last messages, and then end the WebSocket.
        session.outbox.close()
        ignore(
          @async.with_timeout_opt(flush_milliseconds, () => {
            writer.wait()
            ws.send_close()
          }) catch {
            _ => None
          },
        )
      }
      group.return_immediately()
    })
  }
  let failure = try {
    run()
    None
  } catch {
    error => Some(error)
  }
  if connection.accepted.val {
    @async.protect_from_cancel(() => {
      (service.disconnected)(connection, cause.val) catch {
        _ => ()
      }
    })
  }
  if failure is Some(error) && @async.is_being_cancelled() {
    raise error
  }
  { cancelled: cancelled.val, }
}
