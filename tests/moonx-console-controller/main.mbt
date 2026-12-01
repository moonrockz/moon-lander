///|
extern "C" fn prepare_console() -> Int32 = "lander_moonx_console_prepare"

///|
// Module initialization precedes the compiler's ordinary async main entry.
let console_setup : Int32 = prepare_console()

///|
#borrow(runner, wasm, node, owner)
extern "C" fn start_console(
  runner : String,
  runner_length : Int32,
  wasm : String,
  wasm_length : Int32,
  node : String,
  node_length : Int32,
  owner : String,
  owner_length : Int32,
  mode : Int32,
) -> Int32 = "lander_moonx_console_start"

///|
extern "C" fn resume_console() -> Int32 = "lander_moonx_console_resume"

///|
extern "C" fn send_event(kind : Int32) -> Int32 = "lander_moonx_console_event"

///|
extern "C" fn last_error() -> Int32 = "lander_moonx_console_error"

///|
extern "C" fn close_console() -> Unit = "lander_moonx_console_close"

///|
extern "C" fn process_running(pid : Int32) -> Int32 = "lander_moonx_process_running"

///|
priv enum ConsoleTarget {
  Baseline
  BaselineGroup
  Launcher
  LauncherGroup
  PayloadGroup
  NativeGroup
  NativePayloadGroup
}

///|
priv enum ConsoleEvent {
  Interrupt
  Break
}

///|
suberror ControllerInputError {
  InvalidControllerInput(String)
}

///|
fn ConsoleTarget::parse(
  input : String,
) -> ConsoleTarget raise ControllerInputError {
  match input {
    "baseline" => Baseline
    "baseline-group" => BaselineGroup
    "launcher" => Launcher
    "launcher-group" => LauncherGroup
    "payload-group" => PayloadGroup
    "native-group" => NativeGroup
    "native-payload-group" => NativePayloadGroup
    _ => raise InvalidControllerInput(input)
  }
}

///|
fn ConsoleEvent::parse(
  input : String,
) -> ConsoleEvent raise ControllerInputError {
  match input {
    "CTRL_C" => Interrupt
    "CTRL_BREAK" => Break
    _ => raise InvalidControllerInput(input)
  }
}

///|
async fn main {
  assert_eq(@env.get_env_var("OS"), Some("Windows_NT"))
  assert_eq(console_setup, 0)
  let args = @env.args()
  assert_eq(args.length(), 6)
  let target = ConsoleTarget::parse(args[1])
  let runner = args[2]
  let wasm = args[3]
  let node = args[4]
  let owner = args[5]
  let server = @socket.TcpServer(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let pid = start_console(
    runner,
    runner.length(),
    wasm,
    wasm.length(),
    node,
    node.length(),
    owner,
    owner.length(),
    match target {
      Baseline => 1
      BaselineGroup => 3
      Launcher => 0
      LauncherGroup => 2
      PayloadGroup => 6
      NativeGroup => 10
      NativePayloadGroup => 14
    },
  )
  let error = last_error()
  assert_true(pid != 0, msg="CreateProcessW: " + error.to_string())
  defer close_console()
  @stdio.stdout.text.write(
    "CONTROL_ADDR=" +
    server.local_addr().to_string() +
    "\nCONSOLE_PID=" +
    pid.to_string() +
    "\n",
  )
  assert_eq(resume_console(), 0)
  @async.with_task_group(group => {
    let connected = Ref(false)
    let exchange = group.spawn(no_wait=true, () => {
      let control = server.accept()
      connected.val = true
      defer control.close()
      let reader = @io.Utf8Reader(control)
      let writer = @io.Utf8Writer(control)
      let kind = ConsoleEvent::parse(reader.read_until("\n").unwrap())
      assert_eq(send_event(if kind is Interrupt { 0 } else { 1 }), 0)
      writer.write("CTRL_SENT\n")
      // The checker asks about the real Node PID after parent wait completes.
      let input = reader.read_until("\n").unwrap()
      guard input.strip_prefix("CHECK_NODE=") is Some(text) else {
        raise InvalidControllerInput(input)
      }
      let pid = @string.parse_int(text)
      writer.write("NODE_RUNNING=" + process_running(pid).to_string() + "\n")
      writer.write("DONE\n")
    })
    let status = @process.wait_pid(pid)
    @stdio.stdout.text.write("CONSOLE_STATUS=" + status.to_string() + "\n")
    // A live exchange keeps this controller alive through process inspection.
    // A startup failure before the checker connects must still close the pipes.
    if connected.val {
      exchange.wait()
    }
  })
}
