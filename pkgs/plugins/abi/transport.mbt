///|
/// One instance of a native plugin, owned by the C stub.
priv type Instance

///|
extern "C" fn instance_create(table : ServiceTable) -> Instance = "moonlander_abi_create"

///|
#borrow(instance)
extern "C" fn instance_create_status(instance : Instance) -> UInt32 = "moonlander_abi_create_status"

///|
#borrow(instance)
extern "C" fn instance_out_of_memory(instance : Instance) -> Bool = "moonlander_abi_out_of_memory"

///|
#borrow(instance)
extern "C" fn instance_live(instance : Instance) -> Bool = "moonlander_abi_live"

///|
#borrow(instance)
extern "C" fn instance_destroy(instance : Instance) = "moonlander_abi_destroy"

///|
#borrow(instance, request)
extern "C" fn instance_call(
  instance : Instance,
  operation : Int32,
  request : Bytes,
  length : Int32,
) -> UInt32 = "moonlander_abi_call"

///|
#borrow(instance)
extern "C" fn response_state(instance : Instance) -> Int32 = "moonlander_abi_response_state"

///|
#borrow(instance)
extern "C" fn response_length(instance : Instance) -> Int32 = "moonlander_abi_response_length"

///|
#borrow(instance, out)
extern "C" fn response_take(instance : Instance, out : FixedArray[Byte]) = "moonlander_abi_response_take"

///|
#borrow(instance)
extern "C" fn log_count(instance : Instance) -> Int32 = "moonlander_abi_log_count"

///|
#borrow(instance)
extern "C" fn log_level(instance : Instance, index : Int32) -> UInt32 = "moonlander_abi_log_level"

///|
#borrow(instance)
extern "C" fn log_length(instance : Instance, index : Int32) -> Int32 = "moonlander_abi_log_length"

///|
#borrow(instance, out)
extern "C" fn log_copy(
  instance : Instance,
  index : Int32,
  out : FixedArray[Byte],
) = "moonlander_abi_log_copy"

///|
#borrow(instance)
extern "C" fn log_clear(instance : Instance) = "moonlander_abi_log_clear"

///|
#borrow(instance)
extern "C" fn take_wake(instance : Instance) -> Bool = "moonlander_abi_take_wake"

///|
/// The ABI code of an operation.
fn operation_code(operation : @plugins.Operation) -> UInt32 {
  match operation {
    Describe => OPERATION_DESCRIBE
    Start => OPERATION_START
    Handle => OPERATION_HANDLE
    Tick => OPERATION_TICK
    Stop => OPERATION_STOP
  }
}

///|
/// The log level of an ABI level code. An unknown code is an error entry.
fn log_level_of(code : UInt32) -> @logging.Level {
  match code {
    LOG_TRACE => Trace
    LOG_DEBUG => Debug
    LOG_INFO => Information
    LOG_WARN => Warning
    _ => Error
  }
}

///|
/// The connection to one instance of a native plugin.
priv struct NativeTransport {
  instance : Instance
  log : @plugins.PluginLog
}

///|
/// Write the log entries of `create` or of the last call to `log`, in their order.
fn write_log(instance : Instance, log : @plugins.PluginLog) -> Unit {
  for index in 0..<log_count(instance) {
    let text = FixedArray::make(log_length(instance, index), b'\x00')
    log_copy(instance, index, text)
    log.write(
      log_level_of(log_level(instance, index)),
      @utf8.decode_lossy(Bytes::from_array(text)[:]),
    )
  }
  log_clear(instance)
}

///|
/// Make one call. The call blocks the event loop of the host until it returns.
fn NativeTransport::respond(
  self : NativeTransport,
  operation : @plugins.Operation,
  request : Bytes,
) -> @plugins.Response raise @plugins.TransportFault {
  guard instance_live(self.instance) else {
    raise Lost("the plugin was released, and the host cannot call it again")
  }
  let code = instance_call(
    self.instance,
    operation_code(operation).reinterpret_as_int(),
    request,
    request.length(),
  )
  write_log(self.instance, self.log)
  match response_state(self.instance) {
    0 => ()
    1 => {
      response_take(self.instance, [])
      raise Lost("the plugin gave a response length with no response data")
    }
    _ => {
      response_take(self.instance, [])
      raise Lost("the plugin gave a response of more than 2147483647 bytes")
    }
  }
  let body = FixedArray::make(response_length(self.instance), b'\x00')
  response_take(self.instance, body)
  let body = Bytes::from_array(body)
  match code {
    STATUS_SUCCESS => { status: Success, body, }
    STATUS_REJECTED => { status: Rejected, body, }
    STATUS_FAILURE => { status: Failure, body, }
    _ =>
      {
        status: Failure,
        body: @utf8.encode(
          "the plugin gave the unknown status \{code}: \{@utf8.decode_lossy(body[:])}",
        ),
      }
  }
}

///|
impl @plugins.Transport for NativeTransport with fn call(
  self,
  operation,
  request,
) {
  self.respond(operation, request)
}

///|
impl @plugins.Transport for NativeTransport with fn enforcement(_self) {
  NotEnforced
}

///|
impl @plugins.Transport for NativeTransport with fn wake_flag(self) {
  Some(@plugins.WakeFlag::new(() => take_wake(self.instance)))
}

///|
/// A native plugin runs in the host process. Nothing can end its calls, a call blocks
/// the event loop of the host until it returns, and a crash of the plugin ends the
/// host. The connection calls `create` and writes its log entries, and its release calls
/// `destroy`. A call after the release fails with `TransportFault::Lost`.
pub impl @plugins.Plugin for NativePlugin with fn connect(
  self,
  log,
  _limit,
  body,
) {
  let instance = instance_create(self.table)
  if instance_out_of_memory(instance) {
    raise NoMemory
  }
  write_log(instance, log)
  let status = instance_create_status(instance)
  if status != 0 {
    raise CreateFailed(status~)
  }
  defer instance_destroy(instance)
  body({ instance, log, })
}
