///|
/// The export of each operation, in the order of `operations`.
let operations : Array[(@plugins.Operation, String)] = [
  (Describe, "moonlander_describe"),
  (Start, "moonlander_start"),
  (Handle, "moonlander_handle"),
  (Tick, "moonlander_tick"),
  (Stop, "moonlander_stop"),
]

///|
/// The type of each operation export.
fn export_signature() -> @engine.Signature {
  @engine.Signature::new([], [I32])
}

///|
/// Check that the module exports a function `() -> i32` for each operation. No
/// guest code runs. An export of a function whose type the engine does not give
/// passes, and the first call checks it.
fn check_exports(module_ : @engine.Module) -> Unit raise WasmError {
  let exports = module_.exports()
  for operation in operations {
    let name = operation.1
    match exports.search_by(each => each.name == name) {
      None => raise MissingExport(name)
      Some(index) =>
        match exports[index].kind {
          Function(None) => ()
          Function(Some(signature)) =>
            if signature != export_signature() {
              raise WrongExport(name~, found=signature.to_string())
            }
          Table => raise WrongExport(name~, found="a table")
          Memory => raise WrongExport(name~, found="a memory")
          Global => raise WrongExport(name~, found="a global")
          Tag => raise WrongExport(name~, found="a tag")
        }
    }
  }
}

///|
/// The text of an engine error.
fn engine_error_text(error : @engine.EngineError) -> String {
  match error {
    Invalid(reason) => reason
    FeatureUnsupported(feature) =>
      "the engine does not support the feature \{feature.name()}"
    LinkError(import_, reason) => "\{import_}: \{reason}"
    CeilingBelowInitial(ceiling, initial) =>
      "a memory needs \{initial} pages at the start, more than the memory limit of \{ceiling} pages"
    Start(error) => "the start function failed: \{call_error_text(error)}"
  }
}

///|
/// The text of an engine call error.
fn call_error_text(error : @engine.CallError) -> String {
  match error {
    Trap(kind) => trap_text(kind)
    BudgetExhausted => "the instruction budget is exhausted"
    Interrupted => "the call was interrupted"
    MemoryLimit => "the memory limit is reached"
    Host(HostError(message)) => message
    Host(Exit(code)) => "a host function exited with \{code}"
    UnknownExport(name) => "no export \{name}"
    ArgumentMismatch(name, reason) => "\{name}: \{reason}"
    Unusable => "the plugin is unusable after an earlier fault"
  }
}

///|
fn trap_text(kind : @engine.TrapKind) -> String {
  match kind {
    Unreachable => "unreachable code"
    MemoryOutOfBounds => "memory access out of bounds"
    DivideByZero => "integer division by zero"
    IntegerOverflow => "integer overflow"
    InvalidConversion => "invalid conversion to integer"
    StackExhausted => "call stack exhausted"
    IndirectCall => "indirect call type mismatch"
    TableOutOfBounds => "table access out of bounds"
    Host => "a host function trapped"
    Other => "a trap"
  }
}

///|
/// The level of an Extism log entry.
fn log_level(level : @extism.LogLevel) -> @logging.Level {
  match level {
    Trace => Trace
    Debug => Debug
    Info => Information
    Warn => Warning
    Error => Error
  }
}

///|
/// A WASI output that writes each piece to the log at `level`, without the line
/// end.
fn log_output(
  log : @plugins.PluginLog,
  level : @logging.Level,
) -> (BytesView) -> Unit {
  bytes => {
    let text = @utf8.decode_lossy(bytes)
    let text = text.trim_end(chars="\r\n").to_owned()
    if text != "" {
      log.write(level, text)
    }
  }
}

///|
/// The manifest of an instance with the call limit `limit`.
fn WasmPlugin::manifest(
  self : WasmPlugin,
  log : @plugins.PluginLog,
  limit : @lander_core.TimeLimit,
) -> @extism.Manifest {
  let policy = @extism.Policy::default()
    .http(self.http)
    .config(if self.config.is_empty() { Empty } else { Values(self.config) })
    .variables(
      match self.variables {
        Some(limit) => Session(limit)
        None => Empty
      },
    )
    .logging(Sink(Trace, (level, text) => log.write(log_level(level), text)))
  let mut sandbox = @wasi.Sandbox::new()
    .stdout(log_output(log, Information))
    .stderr(log_output(log, Warning))
  if self.clock is Some(clock) {
    sandbox = sandbox.clock(clock)
  }
  if self.random is Some(random) {
    sandbox = sandbox.random(random)
  }
  let limits = @extism.Limits::default()
    .plugin_memory(self.memory.pages)
    .kernel_memory(self.memory.pages)
    .deadline(
      @engine.Deadline::parse(limit.to_millis()) catch {
        _ => abort("a time limit has at least 1 ms")
      },
    )
  self.base.policy(policy).limits(limits).wasi(sandbox)
}

///|
/// Load an instance of the plugin. The exports are checked before the engine
/// links the imports, and the imports before the module runs.
fn WasmPlugin::load(
  self : WasmPlugin,
  log : @plugins.PluginLog,
  limit : @lander_core.TimeLimit,
) -> WasmTransport raise WasmError {
  let engine = @engine.Engine::default()
  let module_ = engine.compile(self.module_) catch {
    error => raise InvalidModule(engine_error_text(error))
  }
  check_exports(module_)
  let plugin = @extism.Plugin::load(self.manifest(log, limit), engine~) catch {
    UnlinkedImport(module_name, name) =>
      raise UnknownImport("\{module_name}.\{name}")
    WrongSignature(import_, reason) => raise WrongImport(import_~, reason~)
    Engine(error) => raise InvalidModule(engine_error_text(error))
  }
  let exports = operations.map(operation => {
    @extism.ExportName::parse(operation.1) catch {
      _ => abort("the export names are valid")
    }
  })
  let enforcement : @plugins.Enforcement = match plugin.bounds().interruption {
    Enforced => Enforced
    NotEnforced => NotEnforced
  }
  { plugin, exports, limit, enforcement, }
}

///|
/// The instance of a wasm plugin.
priv struct WasmTransport {
  plugin : @extism.Plugin
  /// The export of each operation, in the order of `operations`.
  exports : Array[@extism.ExportName]
  limit : @lander_core.TimeLimit
  enforcement : @plugins.Enforcement
}

///|
fn WasmTransport::export_of(
  self : WasmTransport,
  operation : @plugins.Operation,
) -> @extism.ExportName {
  let index = match operation {
    Describe => 0
    Start => 1
    Handle => 2
    Tick => 3
    Stop => 4
  }
  self.exports[index]
}

///|
/// The response or the fault of one call.
fn WasmTransport::respond(
  self : WasmTransport,
  operation : @plugins.Operation,
  request : Bytes,
) -> @plugins.Response raise @plugins.TransportFault {
  let body = self.plugin.call(self.export_of(operation), request) catch {
    Plugin(1, text) => return { status: Rejected, body: @utf8.encode(text), }
    Plugin(2, text) | Plugin(0, text) =>
      return { status: Failure, body: @utf8.encode(text), }
    Plugin(code, text) =>
      return {
        status: Failure,
        body: @utf8.encode(
          "the plugin gave the unknown status \{code}: \{text}",
        ),
      }
    Engine(Interrupted) | Engine(BudgetExhausted) =>
      raise LimitReached(self.limit)
    Engine(MemoryLimit) | MemoryLimit(_) => raise MemoryLimitReached
    Engine(Trap(kind)) => raise Trapped(trap_text(kind))
    Engine(Host(HostError(message))) =>
      raise Trapped("a host function failed: \{message}")
    Engine(Host(Exit(code))) =>
      raise Trapped("a host function exited with \{code}")
    Engine(error) => raise Lost(call_error_text(error))
    Denied(call) => raise Denied(function=call.function)
    Exit(code) => raise Trapped("the plugin exited with \{code}")
    HostFunction(function, message) =>
      raise Trapped("the host function \{function} failed: \{message}")
    Limit(name) =>
      raise Trapped("the plugin went past the limit of its \{name}")
    Initialization(Interrupted) | Initialization(BudgetExhausted) =>
      raise LimitReached(self.limit)
    Initialization(MemoryLimit) => raise MemoryLimitReached
    Initialization(error) =>
      raise Trapped(
        "the guest runtime did not start: \{call_error_text(error)}",
      )
    UnknownExport(name) => raise Lost("the plugin has no export \{name}")
  }
  { status: Success, body, }
}

///|
impl @plugins.Transport for WasmTransport with fn call(self, operation, request) {
  self.respond(operation, request)
}

///|
impl @plugins.Transport for WasmTransport with fn enforcement(self) {
  self.enforcement
}

///|
/// A call blocks the event loop of the host until it returns. A native host ends
/// a call at the call limit; a js host cannot, and the enforcement says so.
pub impl @plugins.Plugin for WasmPlugin with fn connect(self, log, limit, body) {
  body(self.load(log, limit))
}
