///|
/// A plugin in a worker process (WRK-1). Each connection starts one process with the
/// program, its arguments and its environment. The program serves one plugin with
/// `@plugins_worker.serve`; it can be a separate program or a worker mode of the
/// application's own program. A worker is not a sandbox: it has the file and network
/// access of the user.
pub struct WorkerPlugin {
  priv program : @lander_core.AbsolutePath
  priv args : Array[String]
  priv environment : WorkerEnvironment
  priv frame_limit : @plugins.FrameLimit
}

///|
/// A worker plugin that starts `program` with `args`. The worker gets only the
/// variables of `environment`, and a frame of the worker has at most `frame_limit`
/// bytes.
pub fn WorkerPlugin::new(
  program : @lander_core.AbsolutePath,
  args~ : ArrayView[String] = [],
  environment~ : WorkerEnvironment = WorkerEnvironment::empty(),
  frame_limit~ : @plugins.FrameLimit = @plugins.FrameLimit::default(),
) -> WorkerPlugin {
  { program, args: args.to_owned(), environment, frame_limit, }
}

///|
/// What the reader of standard output gives to the waiting call.
priv enum Delivery {
  /// The reply of the call.
  Reply(@plugins.Response)
  /// The connection broke, for this reason.
  Broken(String)
}

///|
/// The connection to one worker process.
priv struct WorkerTransport {
  process : @child.Process
  writer : @channel.FrameWriter
  replies : @async.Queue[Delivery]
  wake : Ref[Bool]
  broken : Ref[String?]
  limit : @lander_core.TimeLimit
}

///|
/// Dispatch the frames of the worker until its standard output ends or a frame breaks
/// the contract, and give the reason of the end.
async fn WorkerTransport::dispatch(
  self : WorkerTransport,
  log : @plugins.PluginLog,
  limit : @plugins.FrameLimit,
  exited : @async.Task[Int32],
) -> String {
  while @channel.read_frame(self.process.stdout, limit) is Some(frame) {
    match frame {
      Log(level, text) => log.write(level, text)
      Wake => self.wake.val = true
      Reply(status, body) => self.replies.put(Reply({ status, body, }))
      Call(_, _) =>
        return "the worker broke the message contract: it sent a call frame"
    }
  }
  "the worker ended with \{exit_text(exited.wait())}"
}

///|
/// Read the frames of the worker until its standard output ends. A log frame goes to
/// `log`, a wake frame sets the wake flag, and a reply goes to the waiting call. The end
/// of the output, or a frame that breaks the contract, breaks the connection.
async fn WorkerTransport::read_frames(
  self : WorkerTransport,
  log : @plugins.PluginLog,
  limit : @plugins.FrameLimit,
  exited : @async.Task[Int32],
) -> Unit {
  let reason = self.dispatch(log, limit, exited) catch {
    error if @async.is_being_cancelled() => raise error
    @io.ReaderError::UnexpectedEof =>
      "the worker ended in the middle of a frame with \{exit_text(exited.wait())}"
    error => "the worker broke the message contract: \{error}"
  }
  if self.broken.val is None {
    self.broken.val = Some(reason)
  }
  self.replies.put(Broken(reason))
}

///|
/// Send a call and wait for its reply, both within the call limit. At the limit the
/// host ends the worker by force.
async fn WorkerTransport::respond(
  self : WorkerTransport,
  operation : @plugins.Operation,
  request : Bytes,
) -> @plugins.Response {
  if self.broken.val is Some(reason) {
    raise @plugins.TransportFault::Lost(reason)
  }
  let delivery = @async.with_timeout_opt(self.limit.to_millis(), () => {
    // A failed write means that the worker ended; the reader then gives the reason.
    self.writer.send(Call(operation, request)) catch {
      error if @async.is_being_cancelled() => raise error
      _ => ()
    }
    self.replies.get()
  }) catch {
    error if @async.is_being_cancelled() => raise error
    error => Some(Broken(error.to_string()))
  }
  match delivery {
    Some(Reply(response)) => response
    Some(Broken(reason)) => raise @plugins.TransportFault::Lost(reason)
    None => {
      self.broken.val = Some(
        "the host ended the worker at the call limit of \{self.limit.to_millis()} ms",
      )
      self.process.cancel()
      raise @plugins.TransportFault::LimitReached(self.limit)
    }
  }
}

///|
impl @plugins.Transport for WorkerTransport with fn call(
  self,
  operation,
  request,
) {
  self.respond(operation, request)
}

///|
impl @plugins.Transport for WorkerTransport with fn enforcement(_self) {
  Enforced
}

///|
impl @plugins.Transport for WorkerTransport with fn wake_flag(self) {
  Some(
    @plugins.WakeFlag::new(() => {
      let woken = self.wake.val
      self.wake.val = false
      woken
    }),
  )
}

///|
/// Write each line of standard error to `log` at the warning level.
async fn read_errors(
  stream : @child.ReadFromProcess,
  log : @plugins.PluginLog,
) -> Unit {
  let cutter = LineCutter::new()
  while (stream.read() catch { _ => None }) is Some(chunk) {
    for line in cutter.feed(chunk[:]) {
      log.write(Warning, line)
    }
  }
  if cutter.finish() is Some(line) {
    log.write(Warning, line)
  }
}

///|
/// The time that the host waits for the last lines of standard error after the worker
/// ended. A process that the worker started can keep the stream open.
let error_drain : Int32 = 1000

///|
/// The connection starts the worker with pipes and only the given environment. The
/// host enforces the call limit: at the limit it ends the worker by force, and the call
/// fails with `TransportFault::LimitReached`. When the worker ends before its release,
/// each call fails with `TransportFault::Lost` and names how the worker ended.
///
/// The release closes the standard input of the worker and waits for its end within the
/// call limit; after that, or when the connection is cancelled, the host ends the worker
/// by force. The connection does not end before the worker process ends.
pub impl @plugins.Plugin for WorkerPlugin with fn connect(
  self,
  log,
  limit,
  body,
) {
  @async.with_task_group(group => {
    let process = @child.spawn(
      group,
      self.program.to_string(),
      self.args,
      extra_env=self.environment.for_process(platform_variables()),
      inherit_env=false,
      stdin=FeedFromParent,
      stdout=Collect,
      stderr=Collect,
      no_console_window=true,
      cancel_handler=@child.hard_cancel(),
      accepted_exit_code=_ => true,
    ) catch {
      error if @async.is_being_cancelled() => raise error
      error => raise StartFailed(program=self.program, reason=error.to_string())
    }
    let exited = group.spawn(() => process.wait())
    let transport : WorkerTransport = {
      process,
      writer: @channel.FrameWriter::new(process.stdin),
      replies: @async.Queue(kind=Unbounded),
      wake: Ref(false),
      broken: Ref(None),
      limit,
    }
    group.spawn_bg(no_wait=true, () => {
      transport.read_frames(log, self.frame_limit, exited)
    })
    let errors = group.spawn(no_wait=true, () => {
      read_errors(process.stderr, log)
    })
    body(transport)
    process.stdin.close()
    let code = match
      @async.with_timeout_opt(limit.to_millis(), () => exited.wait()) {
      Some(code) => code
      None => {
        process.cancel()
        exited.wait()
      }
    }
    ignore(@async.with_timeout_opt(error_drain, () => errors.wait()))
    log.write(Debug, "the worker ended with \{exit_text(code)}")
  })
}
