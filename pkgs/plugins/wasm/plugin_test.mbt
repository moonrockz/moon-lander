///|
/// The error of `make`, or `None`.
fn[T] error_of(make : () -> T raise) -> Error? {
  try {
    ignore(make())
    None
  } catch {
    error => Some(error)
  }
}

///|
test "a memory limit has from 1 to 65536 pages" {
  for pages in [0, -1, 65537] {
    let error = error_of(() => @plugins_wasm.MemoryLimit::pages(pages))
    assert_true(
      error is Some(@plugins_wasm.WasmError::InvalidMemoryLimit(pages=p)) &&
      p == pages,
    )
  }
  for pages in [1, 1024, 65536] {
    assert_eq(@plugins_wasm.MemoryLimit::pages(pages).to_pages(), pages)
  }
}

///|
test "the default memory limit is 64 MiB" {
  assert_eq(@plugins_wasm.MemoryLimit::default().to_pages(), 1024)
}

///|
fn host_function(space : String, name : String) -> @extism.HostFunction raise {
  @extism.HostFunction::new(
    @extism.Namespace::parse(space),
    @extism.FunctionName::parse(name),
    @engine.Signature::new([], []),
    (_, _) => [],
  )
}

///|
test "an application permits host functions with distinct names" {
  ignore(
    @plugins_wasm.WasmPlugin::new(b"")
    .permit(host_function("acme", "launch"))
    .permit(host_function("acme", "land")),
  )
}

///|
test "a second host function with one name cannot be permitted" {
  let plugin = @plugins_wasm.WasmPlugin::new(b"").permit(
    host_function("acme", "launch"),
  )
  let error = error_of(() => plugin.permit(host_function("acme", "launch")))
  assert_true(
    error
    is Some(
      @plugins_wasm.WasmError::InvalidHostFunction(
        function="acme.launch",
        rule=AlreadyPermitted,
      ),
    ),
  )
}

///|
test "a host function in the Extism namespace cannot be permitted" {
  let error = error_of(() => {
    @plugins_wasm.WasmPlugin::new(b"").permit(
      host_function("extism:host/env", "alloc"),
    )
  })
  assert_true(
    error
    is Some(
      @plugins_wasm.WasmError::InvalidHostFunction(
        function="extism:host/env.alloc",
        rule=ReservedNamespace,
      ),
    ),
  )
}

///|
test "the error of a memory limit names the pages and the range" {
  let error = error_of(() => @plugins_wasm.MemoryLimit::pages(0))
  guard error is Some(@plugins_wasm.WasmError::InvalidMemoryLimit(_) as error) else {
    fail("no memory limit error")
  }
  inspect(
    error.message(),
    content="the memory limit of 0 pages is not from 1 to 65536 pages",
  )
}

///|
test "the error of a host function names the function and the rule" {
  let errors = [
    error_of(() => {
      @plugins_wasm.WasmPlugin::new(b"").permit(
        host_function("extism:host/env", "alloc"),
      )
    }),
    error_of(() => {
      @plugins_wasm.WasmPlugin::new(b"")
      .permit(host_function("acme", "launch"))
      .permit(host_function("acme", "launch"))
    }),
  ]
  let messages = errors.map(error => {
    guard error
      is Some(@plugins_wasm.WasmError::InvalidHostFunction(..) as error) else {
      "another error"
    }
    error.message()
  })
  inspect(
    messages.join("\n"),
    content=(
      #|the host function extism:host/env.alloc cannot be permitted: the namespace extism:host/env belongs to the Extism kernel
      #|the host function acme.launch cannot be permitted: it is already permitted
    ),
  )
}
