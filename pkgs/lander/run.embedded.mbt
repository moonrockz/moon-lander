///|
/// Build the host from its stored factory and run it with the embedded driver
/// on wasm and wasm-gc, without starting an event loop or ending the process.
pub fn[S] run(
  builder : @hosting.HostBuilder[S],
  command : @hosting.Hook[S],
) -> Unit {
  let host = @hosting.build_ready(builder)
  ignore(@hosting.run_embedded(host, command))
}
