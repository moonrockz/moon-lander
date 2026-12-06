// The embedded host on wasm-gc without a driver (spec actors,
// "Unsupported runtime target"): an actor operation that waits leaves the
// command suspended with the typed failure, and the program does not stop.

///|
/// The protocol of the actor that waits.
priv enum Waiter {
  Value(@actors.Reply[Int32])
}

///|
test "an actor that waits with no driver is the typed suspension failure" {
  let host = @hosting.builder(@lander_core.AppName::parse("actors-embedded"), [])
    |> @hosting.error_report((_, _) => ())
    |> @hosting.build(_ => ())
  let outcome = @hosting.run_embedded(host, _ => {
    @actors.scope(scope => {
      let actor = scope.start((), (_, message : Waiter) => {
        let Value(reply) = message
        @runtime.sleep(50)
        ignore(reply.send(7))
        Continue(())
      })
      ignore(actor.ask(reply => Value(reply)))
    })
  })
  assert_eq(outcome.exit_code().to_int(), 1)
  assert_true(outcome.failures() is [@hosting.CommandSuspended])
}
