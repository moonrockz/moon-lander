///|
/// The counts of a session at its end.
priv struct SessionEnd {
  cancelled : Int32
}

///|
/// The text that a cancelled call gets in its Completion.
let cancelled_text : String = "Invocation canceled by the server."

///|
/// Read one WebSocket message as text. A message that is far over the limit
/// ends the read, so a client cannot make the server hold a very large message.
async fn read_text(
  message : @websocket.Message,
  limit : @signalr.SizeLimit,
) -> String {
  let cap = limit.to_bytes() * 4 + 4
  let buffer = Buffer()
  while message.read() is Some(chunk) {
    buffer.write_bytesview(chunk)
    guard buffer.length() <= cap else {
      fail("The message is over the maximum message size of \{limit}.")
    }
  }
  @utf8.decode(buffer.to_bytes())
}

///|
/// Run one WebSocket connection until it ends: the protocol state machine, the
/// handler tasks, the keep-alive timers and the drain. Gives the number of
/// calls that the drain cancelled.
async fn run_session(
  ws : @websocket.Conn,
  connection_id : @signalr.ConnectionId,
  options : ServerOptions,
  service : HubService,
  events : @aqueue.Queue[SessionEvent],
) -> SessionEnd {
  let connection : Connection = { id: connection_id, events, uploads: Map([]), }
  let deadline = Ref(@async.now() + 250L)
  let cancelled = Ref(0)
  let cause : Ref[DisconnectCause] = Ref(ClosedByServer)
  let connected = Ref(false)
  @async.with_task_group(group => {
    // The reader puts each message into the event queue.
    group.spawn_bg(no_wait=true, () => {
      try {
        for ;; {
          let message = ws.recv()
          let text = read_text(message, options.max_message_size)
          events.put(Text(text))
        }
      } catch {
        error => events.put(TransportEnded(error.to_string())) catch { _ => () }
      }
    })
    // The timer puts a tick into the queue at the next deadline.
    group.spawn_bg(no_wait=true, () => {
      for ;; {
        let wait = deadline.val - @async.now()
        let wait = if wait < 1L {
          1L
        } else if wait > 250L {
          250L
        } else {
          wait
        }
        @async.sleep(wait.to_int())
        events.put(Tick) catch {
          _ => ()
        }
      }
    })
    let mut state = @signalr.ProtocolState::server(
      max_message_size=options.max_message_size,
    )
    let mut timers = @signalr.KeepAlive::new(
      @async.now(),
      interval=options.keep_alive,
      timeout=options.client_timeout,
      handshake_timeout=options.handshake_timeout,
    )
    let tasks : Map[@signalr.InvocationId, @async.Task[Unit]] = Map([])
    let mut draining : Int64? = None
    let send = async fn(outputs : Array[@signalr.Output]) -> Unit {
      for output in outputs {
        if output is Send(text) {
          ws.send_text(text) catch {
            _ => ()
          }
          timers = timers.sent(@async.now())
        }
      }
    }
    let spawn_call = fn(call : @signalr.Call) {
      let id = call.invocation_id
      let run = async fn() -> Unit {
        let outcome : @signalr.Outcome = match call.kind {
          Single =>
            try {
              match (service.invoke)(connection, call) {
                Some(value) => Result(value)
                None => NoResult
              }
            } catch {
              error =>
                Error(error_text(error, call.target, options.detailed_errors))
            }
          Stream =>
            try {
              let stream_id = id.unwrap()
              (service.stream)(connection, call, item => {
                events.put(Item(stream_id, item)) catch {
                  _ => ()
                }
              })
              NoResult
            } catch {
              error =>
                Error(error_text(error, call.target, options.detailed_errors))
            }
        }
        if id is Some(done) {
          events.put(Finished(done, outcome)) catch {
            _ => ()
          }
        }
      }
      let task = group.spawn(allow_failure=true, run)
      if id is Some(key) {
        tasks[key] = task
      }
    }
    let close_with = async fn(
      error : String?,
      why : DisconnectCause,
      allow_reconnect : Bool,
    ) -> Unit {
      let (next, outputs) = state.close(error?, allow_reconnect~)
      state = next
      send(outputs)
      cause.val = why
    }
    for ;; {
      guard !state.is_closed() else { break }
      let event = events.get() catch { _ => break }
      match event {
        Text(text) => {
          let now = @async.now()
          timers = timers.received(now)
          let (next, outputs) = state.receive(text)
          state = next
          send(outputs)
          for output in outputs {
            match output {
              HandshakeCompleted => {
                timers = timers.handshake_completed(now)
                connected.val = true
                (service.connected)(connection) catch {
                  _ => {
                    close_with(
                      Some("The connection was refused."),
                      ClosedByServer,
                      false,
                    )
                    break
                  }
                }
              }
              Dispatch(call) => {
                for stream_id in call.stream_ids {
                  connection.uploads[stream_id] = @aqueue.Queue(kind=Unbounded)
                }
                let refusal = if draining is Some(_) {
                  Some("The server is shutting down.")
                } else {
                  match service.contract().check_call(call) {
                    Ok(_) => None
                    Err(text) => Some(text)
                  }
                }
                match (refusal, call.invocation_id) {
                  (Some(text), Some(id)) => {
                    let (next, out) = state.complete(id, Error(text)) catch {
                      _ => (state, [])
                    }
                    state = next
                    send(out)
                  }
                  (Some(_), None) => ()
                  (None, _) => spawn_call(call)
                }
              }
              UploadItem(stream_id, item) =>
                if connection.uploads.get(stream_id) is Some(queue) {
                  queue.put(Item(item)) catch {
                    _ => ()
                  }
                }
              UploadEnded(stream_id, error) =>
                if connection.uploads.get(stream_id) is Some(queue) {
                  queue.put(Ended(error)) catch {
                    _ => ()
                  }
                  connection.uploads.remove(stream_id)
                }
              CancelRequested(id) =>
                if tasks.get(id) is Some(task) {
                  task.cancel()
                  tasks.remove(id)
                  let (next, out) = state.complete(id, Error(cancelled_text)) catch {
                    _ => (state, [])
                  }
                  state = next
                  send(out)
                }
              CloseReceived(close) => cause.val = ClientClosed(close.error)
              Violation(error) => cause.val = ProtocolViolation(error.message())
              _ => ()
            }
          }
        }
        Finished(id, outcome) => {
          tasks.remove(id)
          let (next, outputs) = state.complete(id, outcome) catch {
            // The call was cancelled and already completed.
            _ => (state, [])
          }
          state = next
          send(outputs)
          if draining is Some(_) && state.open_calls() == 0 {
            close_with(None, ServerStopped, false)
          }
        }
        Item(id, item) => {
          let (next, outputs) = state.send_item(id, item) catch {
            _ => (state, [])
          }
          state = next
          send(outputs)
        }
        Outgoing(target, arguments) => {
          let (next, _, outputs) = state.call(NonBlocking, target, arguments) catch {
            _ =>
              (
                state,
                {
                  invocation_id: None,
                  stream_ids: ReadOnlyArray::from_array([]),
                },
                [],
              )
          }
          state = next
          send(outputs)
        }
        CloseRequested(error, allow_reconnect) =>
          close_with(error, ClosedByServer, allow_reconnect)
        TransportEnded(text) => {
          cause.val = TransportError(text)
          break
        }
        Drain(at) => {
          draining = Some(at)
          if state.open_calls() == 0 || !state.is_open() {
            close_with(None, ServerStopped, false)
          }
        }
        Tick => {
          let now = @async.now()
          if draining is Some(at) && now >= at {
            cancelled.val = tasks.length()
            for _, task in tasks {
              task.cancel()
            }
            tasks.clear()
            close_with(None, ServerStopped, false)
          } else {
            match timers.action(now) {
              WaitUntil(at) => deadline.val = at
              SendPing => {
                let (next, outputs) = state.ping() catch { _ => (state, []) }
                state = next
                send(outputs)
              }
              TimedOut =>
                close_with(
                  Some(
                    "Server timeout elapsed without receiving a message from the client.",
                  ),
                  TimedOut,
                  false,
                )
              HandshakeTimedOut => {
                cause.val = HandshakeTimedOut
                break
              }
            }
          }
        }
      }
    }
    group.return_immediately()
  }) catch {
    _ => ()
  }
  ws.close()
  if connected.val {
    (service.disconnected)(connection, cause.val)
  }
  { cancelled: cancelled.val, }
}
