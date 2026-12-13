///|
fn main raise {
  // The binding and the addressing are pure, so they run on all four targets.
  let ping : @signalr.HubMethod[Unit, Unit] = @signalr.HubMethod::call(
    @signalr.MethodName::parse("ping"),
    @signalr.args0(),
    @signalr.unit(),
  )
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("pings")).server(
    ping,
  )
  let hub = @library.bind(contract).on(ping, (_, _) => ()).build()
  assert_eq(hub.contract().hub_methods().length(), 1)
  let missing = try {
    ignore(@library.bind(contract).build())
    false
  } catch {
    MissingHandlers(names) => names == [ping.name()]
    _ => false
  }
  assert_true(missing)
  let a = @signalr.ConnectionId::parse("a")
  let b = @signalr.ConnectionId::parse("b")
  let members = @library.Membership::empty().connect(a, None).connect(b, None)
  assert_eq(members.resolve(Others(a)), [b])
  println("ok")
}
