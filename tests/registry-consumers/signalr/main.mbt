///|
fn main raise {
  // The protocol core runs one typed exchange on all four targets, with no event loop.
  let add : @library.HubMethod[(Int32, Int32), Int32] = @library.HubMethod::call(
    @library.MethodName::parse("add"),
    @library.args2(@library.int(), @library.int()),
    @library.int(),
  )
  let (pair, _) = @library.MemoryPair::connect()
  let (pair, _, events) = pair.client_call(
    Blocking,
    add.name(),
    add.arguments().encode((2, 3)),
  )
  guard events
    is [
      {
        role: Server,
        output: Dispatch({ invocation_id: Some(id), arguments, .. }),
      },
    ] else {
    fail("expected one call")
  }
  let (a, b) = add.arguments().decode(arguments)
  let (_, events) = pair.on_server(state => {
    state.complete(id, Result(add.result().encode(a + b)))
  })
  guard events is [{ role: Client, output: Completed(_, Result(value)), }] else {
    fail("expected one result")
  }
  assert_eq(add.result().decode(value), 5)
  println("ok")
}
