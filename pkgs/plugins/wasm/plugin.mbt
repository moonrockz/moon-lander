///|
/// The memory limit of a wasm plugin, in wasm pages of 64 KiB. It applies to the
/// memory of the module, and again to the kernel memory that holds the input and
/// output of each call, so a plugin can use at most twice the limit.
#derive(Eq, Debug)
pub struct MemoryLimit {
  priv pages : @engine.PageCount
}

///|
pub extend MemoryLimit with Eq::{equal, not_equal}

///|
pub extend MemoryLimit with @debug.Debug::{to_repr}

///|
/// A limit of `pages` pages of 64 KiB, from 1 to 65536 (4 GiB).
pub fn MemoryLimit::pages(pages : Int32) -> MemoryLimit raise WasmError {
  let count = @engine.PageCount::parse(pages) catch {
    _ => raise InvalidMemoryLimit(pages~)
  }
  { pages: count, }
}

///|
/// The default limit: 1024 pages, 64 MiB.
pub fn MemoryLimit::default() -> MemoryLimit {
  MemoryLimit::pages(1024) catch {
    _ => abort("1024 pages are in the range")
  }
}

///|
/// The number of pages of 64 KiB.
pub fn MemoryLimit::to_pages(self : MemoryLimit) -> Int32 {
  self.pages.pages()
}

///|
/// A plugin in a WebAssembly module that follows the Extism plugin ABI. The module
/// exports `moonlander_describe`, `moonlander_start`, `moonlander_handle`,
/// `moonlander_tick` and `moonlander_stop`, each a function `() -> i32`.
///
/// The plugin has no network, file, environment or process access. Each setting
/// starts at "deny" or "empty": no HTTP, no configuration values, no variables,
/// no host function of the application, and a WASI sandbox with no clock, no
/// random source and no files. WASI output and Extism log entries go to the log of
/// the plugin. Each method gives a new value and does not change this one.
pub struct WasmPlugin {
  priv module_ : Bytes
  /// The module with the permitted host functions. Its builder refuses a function
  /// that breaks a rule, so the functions in it are valid.
  priv base : @extism.Manifest
  priv memory : MemoryLimit
  priv http : @extism.HttpPolicy
  priv config : Map[String, String]
  priv variables : @extism.ByteLimit?
  priv clock : @wasi.Clock?
  priv random : ((Int32) -> Bytes)?
}

///|
/// A plugin from the bytes of a module. The bytes are checked when a host connects
/// to the plugin.
pub fn WasmPlugin::new(module_ : Bytes) -> WasmPlugin {
  {
    module_,
    base: @extism.Manifest::new(module_),
    memory: MemoryLimit::default(),
    http: Deny,
    config: Map([]),
    variables: None,
    clock: None,
    random: None,
  }
}

///|
/// The plugin with the memory limit `limit`.
pub fn WasmPlugin::memory(self : WasmPlugin, limit : MemoryLimit) -> WasmPlugin {
  { ..self, memory: limit, }
}

///|
/// The plugin with HTTP requests of the Extism function `http_request` given to
/// `handler`. The handler decides which requests it makes.
pub fn WasmPlugin::http(
  self : WasmPlugin,
  handler : (@extism.HttpRequest) -> @extism.HttpResponse raise @engine.HostError,
) -> WasmPlugin {
  { ..self, http: Handler(handler), }
}

///|
/// The plugin with the configuration values that the Extism function
/// `config_get` reads.
pub fn WasmPlugin::config(
  self : WasmPlugin,
  values : Map[String, String],
) -> WasmPlugin {
  { ..self, config: Map::from_iter(values.iter()), }
}

///|
/// The plugin with Extism variables, at most `limit` bytes of names and values
/// for each instance.
pub fn WasmPlugin::variables(
  self : WasmPlugin,
  limit : @extism.ByteLimit,
) -> WasmPlugin {
  { ..self, variables: Some(limit), }
}

///|
/// The plugin with the host function `function` permitted. A module can import
/// only the host functions that the application permits.
pub fn WasmPlugin::permit(
  self : WasmPlugin,
  function : @extism.HostFunction,
) -> WasmPlugin raise WasmError {
  let base = self.base.register(function) catch {
    ReservedName(_) =>
      raise InvalidHostFunction(
        function=function.label(),
        rule=ReservedNamespace,
      )
    AlreadyRegistered(_) =>
      raise InvalidHostFunction(
        function=function.label(),
        rule=AlreadyPermitted,
      )
  }
  { ..self, base, }
}

///|
/// The plugin with the WASI clock `clock`.
pub fn WasmPlugin::clock(self : WasmPlugin, clock : @wasi.Clock) -> WasmPlugin {
  { ..self, clock: Some(clock), }
}

///|
/// The plugin with the WASI random source `random`, which gives the requested
/// number of bytes.
pub fn WasmPlugin::random(
  self : WasmPlugin,
  random : (Int32) -> Bytes,
) -> WasmPlugin {
  { ..self, random: Some(random), }
}
