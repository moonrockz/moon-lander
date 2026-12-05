///|
/// A MoonBit service as a wasm plugin. The package of the author is a foreign
/// library (`pkgtype(kind: "foreign_library")` in its `moon.pkg`). It holds one
/// `Guest` value, and it exports `moonlander_describe`, `moonlander_start`,
/// `moonlander_handle`, `moonlander_tick` and `moonlander_stop` with
/// `#export_name`. Each export is a function `() -> Int32` that calls
/// `Guest::serve` with its operation. The package guide has a complete example.
pub struct Guest {
  priv make : () -> @plugins.Service raise
  priv mut instance : Result[@plugins.ServiceInstance, String]?
}

///|
/// Make the guest of the service that `make` gives. The guest calls `make` at its
/// first call, so a module can hold the guest in a top-level value. When `make`
/// raises, each call fails with the text of the error.
pub fn Guest::new(make : () -> @plugins.Service raise) -> Guest {
  { make, instance: None, }
}

///|
/// The log of a guest: each entry goes to the Extism log of the host.
fn log() -> @plugins.PluginLog {
  @plugins.PluginLog::new((level, text) => {
    let offset = store(@utf8.encode(text))
    match level {
      Trace => log_trace(offset)
      Debug => log_debug(offset)
      Information => log_info(offset)
      Warning => log_warn(offset)
      Error | Critical => log_error(offset)
    }
  })
}

///|
fn Guest::instance(self : Guest) -> Result[@plugins.ServiceInstance, String] {
  match self.instance {
    Some(instance) => instance
    None => {
      let instance = Ok((self.make)().instance(log())) catch {
        error => Err("the service cannot be made: \{error}")
      }
      self.instance = Some(instance)
      instance
    }
  }
}

///|
/// Answer the call of `operation`: read the Extism input, let the service answer,
/// write the output or the error text, and give the status code that the export
/// returns.
pub fn Guest::serve(self : Guest, operation : @plugins.Operation) -> Int32 {
  let response : @plugins.Response = match self.instance() {
    Ok(instance) => instance.respond(operation, read_input())
    Err(message) => @plugins.Reply::Failed(message).encode()
  }
  let offset = store(response.body)
  match response.status {
    Success => output_set(offset, response.body.length().to_int64())
    Rejected | Failure => error_set(offset)
  }
  response.status.code().reinterpret_as_int()
}
