///|
/// A plugin for the tests of the serve loop. `handle` writes a log entry and answers with
/// the payload; the event `fault` breaks the call; `wake` sets the wake flag.
struct EchoPlugin {
  wake : Ref[Bool]
  released : Ref[Bool]
}

///|
fn EchoPlugin::new() -> EchoPlugin {
  { wake: Ref(false), released: Ref(false), }
}

///|
impl @plugins.Plugin for EchoPlugin with fn connect(self, log, _limit, body) {
  defer {
    self.released.val = true
  }
  body({ plugin: self, log, })
}

///|
priv struct EchoTransport {
  plugin : EchoPlugin
  log : @plugins.PluginLog
}

///|
impl @plugins.Transport for EchoTransport with fn call(self, operation, request) {
  match @plugins.Request::decode(operation, request) {
    Handle(event, payload) => {
      self.log.write(Information, "event \{event}")
      if event.to_string() == "echo.fault" {
        raise @plugins.TransportFault::Trapped("bad memory access")
      }
      if event.to_string() == "echo.wake" {
        self.plugin.wake.val = true
      }
      @plugins.Reply::Handled(Idle, payload).encode()
    }
    _ => @plugins.Reply::Next(Idle).encode()
  }
}

///|
impl @plugins.Transport for EchoTransport with fn enforcement(_self) {
  NotEnforced
}

///|
impl @plugins.Transport for EchoTransport with fn wake_flag(self) {
  Some(
    @plugins.WakeFlag::new(() => {
      let set = self.plugin.wake.val
      self.plugin.wake.val = false
      set
    }),
  )
}

///|
fn describe(error : Error?) -> String {
  match error {
    Some(error) => error.to_string()
    None => "no error"
  }
}

///|
fn handle(event : String, payload : Bytes) -> @plugins.Frame raise {
  let request = @plugins.Request::Handle(
    @plugins.EventName::parse(event),
    payload,
  )
  Call(Handle, request.encode())
}

///|
/// Run the serve loop with `input` as the bytes from the host, and give the frames of
/// the worker and the error of the loop. `wait` keeps the input open this long after
/// its bytes, so that a wake frame can come.
async fn run(
  plugin : EchoPlugin,
  input : Bytes,
  wait~ : Int32 = 0,
) -> (Array[@plugins.Frame], Error?) {
  let (host_read, worker_write) = @io.memory_pipe()
  let (worker_read, host_write) = @io.memory_pipe()
  let frames = []
  let error : Ref[Error?] = Ref(None)
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      serve_on(
        plugin,
        worker_read,
        worker_write,
        @plugins.FrameLimit::default(),
      ) catch {
        failure => error.val = Some(failure)
      }
      worker_write.close()
    })
    group.spawn_bg(() => {
      host_write.write(input[:])
      if wait > 0 {
        @async.sleep(wait)
      }
      host_write.close()
    })
    while @channel.read_frame(host_read, @plugins.FrameLimit::default())
          is Some(frame) {
      frames.push(frame)
    }
  })
  (frames, error.val)
}

///|
async test "a call gives its log entries, then its reply, and the end of the input ends the loop" {
  let plugin = EchoPlugin::new()
  let input = Bytes::from_array(
    [
      ..handle("echo.say", b"one").encode(),
      ..handle("echo.say", b"two").encode(),
    ],
  )
  let (frames, error) = run(plugin, input)
  assert_true(error is None, msg=describe(error))
  assert_eq(frames, [
    Log(Information, "event echo.say"),
    Reply(Success, @plugins.Reply::Handled(Idle, b"one").encode().body),
    Log(Information, "event echo.say"),
    Reply(Success, @plugins.Reply::Handled(Idle, b"two").encode().body),
  ])
  assert_true(plugin.released.val)
}

///|
async test "a fault of the plugin is a failure reply" {
  let (frames, error) = run(
    EchoPlugin::new(),
    handle("echo.fault", b"").encode(),
  )
  assert_true(error is None, msg=describe(error))
  assert_eq(frames, [
    Log(Information, "event echo.fault"),
    Reply(Failure, @utf8.encode("the plugin trapped: bad memory access")),
  ])
}

///|
async test "a wake request of the plugin gives a wake frame" {
  let (frames, error) = run(
    EchoPlugin::new(),
    handle("echo.wake", b"").encode(),
    wait=300,
  )
  assert_true(error is None, msg=describe(error))
  assert_eq(frames.length(), 3, msg=@debug.to_string(frames))
  assert_eq(frames[2], Wake)
}

///|
async test "a frame that is not a call ends the loop with an error" {
  let (frames, error) = run(EchoPlugin::new(), @plugins.Frame::Wake.encode())
  assert_eq(frames, [])
  guard error is Some(UnexpectedFrame(kind)) else { fail(describe(error)) }
  assert_eq(kind, Wake)
}

///|
async test "input that ends in a frame ends the loop with an error" {
  let (_, error) = run(
    EchoPlugin::new(),
    handle("echo.say", b"x").encode()[:20].to_owned(),
  )
  guard error is Some(BrokenInput) else { fail(describe(error)) }
}

///|
async test "plain text on the input is not a frame" {
  let (_, error) = run(EchoPlugin::new(), b"hello, worker!!!")
  guard error is Some(@plugins.FrameError::WrongMark(_)) else {
    fail(describe(error))
  }
}

///|
test "each worker error names its cause" {
  assert_eq(
    WorkerError::UnexpectedFrame(Reply).message(),
    "the host sent a frame of the kind reply; a worker reads only calls",
  )
  assert_eq(
    WorkerError::BrokenInput.message(),
    "the input of the worker ended in the middle of a frame",
  )
}
